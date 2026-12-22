import AppKit
import Combine
import FacetCore
import FacetHardware
import Foundation
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    nonisolated static let composerBundleID = "com.opalcamera.Opal.v2"
    /// Wait after a plug-in before writing, so a burst of arrivals applies once.
    nonisolated static let arrivalSettle: Duration = .milliseconds(800)
    /// Second apply after a plug-in. The C1 was seen undoing an early apply within a second.
    nonisolated static let arrivalConfirm: Duration = .seconds(3)
    /// Lens settle time per focus step during Refocus. Measured on the C1: 60 ms finds the
    /// same position as 120 ms, in 2.5 s instead of 4 s.
    nonisolated static let refocusSettle: Duration = .milliseconds(60)

    /// Time for the lens to reach the blurred position that makes the autofocus run again.
    nonisolated static let autofocusRestartSettle: Duration = .milliseconds(300)

    let profile = DeviceProfile.opalC1
    let preview = PreviewModel(grabber: FrameGrabber(deviceName: DeviceProfile.opalC1.name))
    private var menuVisible = false
    /// Controls without a slider of their own. Autofocus is the switch of the focus row.
    static let hiddenControls: Set<ControlID> = [.powerLine, .whiteBalanceAuto, .focusAuto]

    var connected: Bool { status.connected }
    @Published private(set) var library: PresetLibrary
    @Published private(set) var working: Preset
    @Published private(set) var isDirty = false
    @Published private(set) var status = StatusModel()
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let store: PresetStore
    private var monitor: DeviceMonitor?
    /// One camera handle, used only inside scheduler work, so never by two writers at once.
    private let slot = DeviceSlot(profile: .opalC1)
    private var scheduler: ApplyScheduler!
    private var observers: [NSObjectProtocol] = []

    init() {
        store = PresetStore(fileURL: PresetStore.defaultFileURL(), profile: .opalC1,
                            seedName: String(localized: "Desk", comment: "Name of the preset created on first launch"))
        let (library, recovered) = store.load()
        self.library = library
        self.working = library.preset(named: library.lastUsed) ?? library.presets[0]
        let profile = self.profile, slot = self.slot
        scheduler = ApplyScheduler(settle: Self.arrivalSettle) { preset in
            slot.apply(preset, profile: profile)
        }
        if recovered != nil {
            status.post(String(localized: "Presets file was unreadable; a backup was kept."))
            try? store.save(library)
        }
        observeComposer()
        let monitor = DeviceMonitor(profile: profile) { [weak self] connected in self?.deviceChanged(connected) }
        self.monitor = monitor
        monitor.start()
    }

    // MARK: Display

    var iconName: String {
        switch status.camera {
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

    /// Writes the working preset to the camera, through the single camera queue.
    /// Arrivals wait and coalesce; a preset change applies at once and supersedes them.
    /// The preset is read when the write runs, so the latest choice wins.
    func applyWorking(_ reason: ApplyReason) {
        guard connected else { return }
        if composerIsRunning { status.composerBlocking(); return }
        Task {
            let make: @Sendable () async -> Preset = { await MainActor.run { self.working } }
            switch reason {
            case .arrival:
                await scheduler.arrival(make, confirmAfter: Self.arrivalConfirm) { outcome in
                    await MainActor.run { self.status.applied(outcome) }
                }
            case .presetChange:
                // nil: superseded by a newer request
                guard let outcome = await scheduler.request(make, settle: .zero) else { return }
                status.applied(outcome)
                if outcome == .ok { await restartAutofocus() }
            }
        }
    }

    /// After a preset change the C1 keeps its lens where it was until something moves in front
    /// of it. This makes it focus again at once, with a short blur.
    private func restartAutofocus() async {
        let profile = self.profile, slot = self.slot
        do {
            try await scheduler.exclusive {
                // Read when the work runs: a newer choice may have turned autofocus off.
                guard await MainActor.run(body: { self.autofocus && self.connected }) else { return }
                try await FocusController.restartAutofocus(device: try slot.device(), profile: profile,
                                                           settle: AppModel.autofocusRestartSettle)
            }
        } catch UVCError.disconnected {
            slot.reset()
            status.applied(.disconnected)
        } catch {
            status.applied(.mismatched([.focusAuto]))
        }
    }

    private func deviceChanged(_ isConnected: Bool) {
        status.connectionChanged(isConnected)
        slot.reset()
        updatePreview()
        if isConnected { applyWorking(.arrival) }
    }

    func menuVisibilityChanged(_ visible: Bool) {
        menuVisible = visible
        updatePreview()
    }

    private func updatePreview() { preview.setWanted(menuVisible && connected) }

    // MARK: Intents

    func select(_ name: String) {
        guard let preset = library.preset(named: name) else { return }
        working = preset
        isDirty = false
        mutate { try $0.markUsed(name) }
        applyWorking(.presetChange)
    }

    /// Live write from a slider. The value goes to the camera and into the working
    /// preset; the saved preset only changes on Save. The write reads the latest value
    /// when it runs, so a fast drag ends on the slider's final position.
    func set(_ id: ControlID, raw: Int) {
        guard let spec = profile.spec(id), !status.isRefocusing else { return }
        let value = Conversions.clamp(raw, to: spec)
        guard working.values[id] != value else { return }
        working.values[id] = value
        isDirty = working != library.preset(named: working.name)
        guard connected, !composerIsRunning else { return }
        let slot = self.slot
        Task {
            do {
                try await scheduler.exclusive {
                    guard let latest = await MainActor.run(body: { self.working.values[id] }) else { return }
                    try slot.write(spec, value: latest)
                }
                if status.camera == .mismatch { status.applied(.ok) }
            } catch UVCError.disconnected {
                slot.reset()
                status.applied(.disconnected)
            } catch {
                status.applied(.mismatched([id]))
            }
        }
    }

    var autofocus: Bool { value(.focusAuto) != 0 }

    /// Part of the preset. Turning it off puts the lens back on the preset's fixed focus,
    /// so the whole preset is applied rather than the switch alone.
    func setAutofocus(_ on: Bool) {
        guard !status.isRefocusing else { return }
        working.values[.focusAuto] = on ? 1 : 0
        isDirty = working != library.preset(named: working.name)
        applyWorking(.presetChange)
    }

    func saveToCurrent() {
        if mutate({ try $0.update(working) }) { isDirty = false }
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
        guard !composerIsRunning, !autofocus, status.refocusStarted() else { return }
        status.dismissNotice()
        let profile = self.profile, slot = self.slot, grabber = preview.grabber
        Task {
            defer { status.refocusEnded() }
            do {
                let value = try await scheduler.exclusive { () async throws -> Int in
                    let refocuser = Refocuser(device: try slot.device(), profile: profile,
                                              grabber: grabber, settle: AppModel.refocusSettle)
                    let value = try await refocuser.run()
                    // Recorded before the queue moves on, so a pending arrival applies this focus.
                    await MainActor.run { self.recordFocus(value) }
                    return value
                }
                status.post(String(localized: "Focus set: \(value)"))
            } catch RefocusError.cameraBusy {
                status.post(String(localized: "Camera busy, try again outside a call."))
            } catch RefocusError.permissionDenied {
                status.post(String(localized: "Camera access denied. Allow Facet in System Settings › Privacy & Security › Camera."))
            } catch FocusSearchError.noContrast {
                status.post(String(localized: "Not enough detail to focus. Add light or face the camera, then try again."))
            } catch RefocusError.disconnected, UVCError.disconnected {
                slot.reset()
                status.applied(.disconnected)
            } catch {
                status.post(String(localized: "Refocus failed."))
            }
        }
    }

    private func recordFocus(_ value: Int) {
        working.values[.focus] = value
        isDirty = working != library.preset(named: working.name)
    }

    func dismissNotice() { status.dismissNotice() }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            status.post(String(localized: "Could not change the login item."))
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
            status.post(Self.text(for: error))
        } catch {
            status.post(String(localized: "Could not save presets."))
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

/// Holds the open camera handle. Touched only from work queued on `ApplyScheduler`,
/// which runs one item at a time; the lock covers `reset()` from the main actor.
final class DeviceSlot: @unchecked Sendable {
    private let profile: DeviceProfile
    private let lock = NSLock()
    private var handle: IOKitUVCDevice?

    init(profile: DeviceProfile) { self.profile = profile }

    func device() throws -> IOKitUVCDevice {
        try lock.withLock {
            if let handle { return handle }
            let opened = try IOKitUVCDevice.open(profile: profile)
            handle = opened
            return opened
        }
    }

    func reset() { lock.withLock { handle = nil } }

    func write(_ spec: ControlSpec, value: Int) throws {
        do { try device().write(spec, value: value) } catch UVCError.disconnected { reset(); throw UVCError.disconnected }
    }

    func apply(_ preset: Preset, profile: DeviceProfile) -> ApplyOutcome {
        guard let device = try? device() else { return .disconnected }
        let outcome = ApplyEngine.apply(preset, profile: profile, to: device)
        if outcome == .disconnected { reset() }
        return outcome
    }
}
