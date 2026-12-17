import AppKit
import Combine
import FacetCore
import FacetHardware
import Foundation
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    enum Status: Equatable {
        case notConnected, ok, mismatch, composerRunning, refocusing
        case message(String)
    }

    nonisolated static let composerBundleID = "com.opalcamera.Opal.v2"
    /// Wait after a plug-in before writing, so a burst of arrivals applies once.
    nonisolated static let arrivalSettle: Duration = .milliseconds(800)
    /// Lens settle time per focus step during Refocus (to confirm on hardware).
    nonisolated static let refocusSettle: Duration = .milliseconds(120)

    let profile = DeviceProfile.opalC1
    /// Controls written on every apply but never shown.
    static let hiddenControls: Set<ControlID> = [.powerLine, .whiteBalanceAuto, .focusAuto]

    @Published private(set) var connected = false
    @Published private(set) var library: PresetLibrary
    @Published private(set) var working: Preset
    @Published private(set) var isDirty = false
    @Published private(set) var status: Status = .notConnected
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let store: PresetStore
    private var monitor: DeviceMonitor?
    private var device: IOKitUVCDevice?
    private var scheduler: ApplyScheduler!
    private var observers: [NSObjectProtocol] = []

    init() {
        store = PresetStore(fileURL: PresetStore.defaultFileURL(), profile: .opalC1,
                            seedName: String(localized: "Desk", comment: "Name of the preset created on first launch"))
        let (library, recovered) = store.load()
        self.library = library
        self.working = library.preset(named: library.lastUsed) ?? library.presets[0]
        let profile = self.profile
        scheduler = ApplyScheduler(settle: Self.arrivalSettle) { preset in
            await Task.detached { Self.applyOnce(preset, profile: profile) }.value
        }
        if recovered != nil {
            status = .message(String(localized: "Presets file was unreadable; a backup was kept."))
            try? store.save(library)
        }
        observeComposer()
        let monitor = DeviceMonitor(profile: profile) { [weak self] connected in self?.deviceChanged(connected) }
        self.monitor = monitor
        monitor.start()
    }

    // MARK: Display

    var iconName: String {
        switch status {
        case .mismatch, .composerRunning: "exclamationmark.triangle"
        default: "camera.aperture"
        }
    }

    var visibleControls: [ControlSpec] {
        profile.controls.filter { !Self.hiddenControls.contains($0.id) }
    }

    func value(_ id: ControlID) -> Int {
        working.values[id] ?? profile.spec(id)?.seed ?? 0
    }

    // MARK: Apply (single entry point)

    enum ApplyReason { case arrival, presetChange }

    /// Writes the working preset to the camera. Arrivals are coalesced by the scheduler;
    /// preset changes apply at once.
    func applyWorking(_ reason: ApplyReason) {
        guard connected else { status = .notConnected; return }
        if composerIsRunning { status = .composerRunning; return }
        let preset = working
        Task {
            let outcome: ApplyOutcome?
            switch reason {
            case .arrival: outcome = await scheduler.request(preset)
            case .presetChange:
                let profile = self.profile
                outcome = await Task.detached { Self.applyOnce(preset, profile: profile) }.value
            }
            guard let outcome else { return }  // superseded by a newer arrival
            switch outcome {
            case .ok: status = .ok
            case .mismatched: status = .mismatch
            case .disconnected: device = nil; status = .notConnected
            }
        }
    }

    nonisolated private static func applyOnce(_ preset: Preset, profile: DeviceProfile) -> ApplyOutcome {
        guard let device = try? IOKitUVCDevice.open(profile: profile) else { return .disconnected }
        return ApplyEngine.apply(preset, profile: profile, to: device)
    }

    private func deviceChanged(_ isConnected: Bool) {
        connected = isConnected
        device = nil
        if isConnected { applyWorking(.arrival) } else { status = .notConnected }
    }

    // MARK: Intents

    func select(_ name: String) {
        guard let preset = library.preset(named: name) else { return }
        working = preset
        isDirty = false
        mutate { try $0.markUsed(name) }
        applyWorking(.presetChange)
    }

    /// Live write from a slider. The value goes to the camera at once and into the
    /// working preset; the saved preset only changes on Save.
    func set(_ id: ControlID, raw: Int) {
        guard let spec = profile.spec(id) else { return }
        let value = Conversions.clamp(raw, to: spec)
        guard working.values[id] != value else { return }
        working.values[id] = value
        isDirty = working != library.preset(named: working.name)
        guard connected, !composerIsRunning else { return }
        do {
            try openDevice().write(spec, value: value)
            if status == .mismatch || status == .notConnected { status = .ok }
        } catch UVCError.disconnected {
            device = nil
            status = .notConnected
        } catch {
            status = .mismatch
        }
    }

    func saveToCurrent() {
        mutate { try $0.update(working) }
        isDirty = false
    }

    func newPreset(named name: String) {
        var preset = working
        preset.name = name
        guard mutate({ try $0.add(preset) }), let added = library.presets.last else { return }
        working = added
        isDirty = false
        mutate { try $0.markUsed(added.name) }
    }

    /// The working preset is always the last-used one, so after a rename its name is `lastUsed`.
    func rename(to name: String) {
        let old = working.name
        if mutate({ try $0.rename(old, to: name) }) { working.name = library.lastUsed }
    }

    func deleteCurrent() {
        if mutate({ try $0.delete(working.name) }) {
            select(library.lastUsed)
        }
    }

    func refocus() {
        guard connected, status != .refocusing else { return }
        status = .refocusing
        let profile = self.profile
        Task {
            do {
                let value = try await Task.detached { () async throws -> Int in
                    let device = try IOKitUVCDevice.open(profile: profile)
                    let refocuser = Refocuser(device: device, profile: profile,
                                              grabber: FrameGrabber(deviceName: profile.name), settle: Self.refocusSettle)
                    return try await refocuser.run()
                }.value
                working.values[.focus] = value
                isDirty = working != library.preset(named: working.name)
                status = .message(String(localized: "Focus set: \(value)"))
            } catch RefocusError.cameraBusy {
                status = .message(String(localized: "Camera busy, try again outside a call."))
            } catch RefocusError.permissionDenied {
                status = .message(String(localized: "Camera access denied. Allow Facet in System Settings › Privacy & Security › Camera."))
            } catch {
                connected = monitor?.isPresent ?? false
                status = connected ? .message(String(localized: "Refocus failed.")) : .notConnected
            }
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            status = .message(String(localized: "Could not change the login item."))
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Helpers

    /// Applies a library change and saves it. Returns false and shows a message on failure.
    @discardableResult
    private func mutate(_ change: (inout PresetLibrary) throws -> Void) -> Bool {
        var copy = library
        do {
            try change(&copy)
            try store.save(copy)
            library = copy
            return true
        } catch let error as PresetError {
            status = .message(Self.text(for: error))
        } catch {
            status = .message(String(localized: "Could not save presets."))
        }
        return false
    }

    private static func text(for error: PresetError) -> String {
        switch error {
        case .emptyName: String(localized: "Name cannot be empty.")
        case .duplicateName: String(localized: "A preset with this name already exists.")
        case .notFound: String(localized: "Preset not found.")
        case .lastPreset: String(localized: "The last preset cannot be deleted.")
        }
    }

    private func openDevice() throws -> IOKitUVCDevice {
        if let device { return device }
        let opened = try IOKitUVCDevice.open(profile: profile)
        device = opened
        return opened
    }

    private var composerIsRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.composerBundleID }
    }

    private func observeComposer() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == AppModel.composerBundleID else { return }
                MainActor.assumeIsolated { self?.applyWorking(.presetChange) }
            })
        }
    }
}
