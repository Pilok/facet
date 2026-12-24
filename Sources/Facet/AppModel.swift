import AppKit
import Combine
import FacetCore
import FacetHardware
import Foundation
import os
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

    /// The icon stays this long without the camera, once the menu is closed: enough for a quick replug.
    nonisolated static let iconDelay: Duration = .seconds(5)
    /// Wait before auto mode measures: the image right after a preset change, and after a
    /// plug-in the second apply (`arrivalSettle` + `arrivalConfirm`).
    nonisolated static let autoSettle: Duration = .milliseconds(1500)
    nonisolated static let autoArrivalSettle: Duration = .seconds(5)

    let profile = DeviceProfile.opalC1
    let preview = PreviewModel(grabber: FrameGrabber(modelID: DeviceProfile.opalC1.modelID))
    private(set) var menuVisible = false
    /// Facet leaves the menu bar with the camera, and keeps running to see it come back.
    @Published var iconVisible = true
    private var iconTask: Task<Void, Never>?
    /// Controls without a slider of their own. Autofocus is the switch of the focus row.
    static let hiddenControls: Set<ControlID> = [.powerLine, .whiteBalanceAuto, .focusAuto]

    var connected: Bool { status.connected }
    @Published private(set) var library: PresetLibrary
    @Published private(set) var working: Preset
    @Published private(set) var isDirty = false
    /// In auto mode `working` starts as the target's settings and follows the light. It is never saved.
    @Published private(set) var isAuto: Bool
    @Published private(set) var isMeasuring = false
    @Published private(set) var status = StatusModel()
    /// Whether `status.notice` reports a failure. Set before the notice itself.
    private(set) var noticeIsError = false
    /// Plugged in, but the last write found no camera to talk to.
    @Published private(set) var isUnreachable = false
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var powerLine: PowerLine
    /// False on a Mac where Facet has never met a C1: the icon stays, and the menu asks for the camera.
    @Published private(set) var hasSeenCamera: Bool

    private let preferences: Preferences
    private var store: PresetStore
    private var monitor: DeviceMonitor?
    /// One camera handle, used only inside scheduler work, so never by two writers at once.
    private let slot = DeviceSlot(profile: .opalC1)
    private var scheduler: ApplyScheduler!
    private var observers: [NSObjectProtocol] = []
    private var autoTask: Task<Void, Never>?
    private var autoRun = 0
    /// False while the camera that was there before Facet is reported.
    private var hasLaunched = false

    init(preferences: Preferences = Preferences()) {
        defer { AppDelegate.model = self }
        self.preferences = preferences
        powerLine = preferences.powerLine
        hasSeenCamera = preferences.hasSeenCamera
        var store = PresetStore(fileURL: PresetStore.defaultFileURL(), profile: .opalC1,
                                seedName: String(localized: "Desk", comment: "Name of the preset created on first launch"))
        let (library, source) = store.load()
        self.store = store
        self.library = library
        self.isAuto = library.autoSelected
        self.working = (library.autoSelected ? library.auto?.base : library.preset(named: library.lastUsed)) ?? library.presets[0]
        let slot = self.slot
        scheduler = ApplyScheduler(settle: Self.arrivalSettle) { slot.apply($0, powerLine: preferences.powerLine) }
        switch source {
        case .file, .absent: break
        case .recovered:
            post(String(localized: "Presets file was unreadable; a backup was kept."))
            try? store.save(library)
        case .blocked: post(Self.blockedText)
        }
        observeComposer()
        let monitor = DeviceMonitor(profile: profile) { [weak self] connected in self?.deviceChanged(connected) }
        self.monitor = monitor
        monitor.start()
        hasLaunched = true
        updateIcon()
    }

    // MARK: Display

    /// Replaces the icon in the menu bar with a warning sign.
    var needsAttention: Bool {
        switch status.camera {
        case .mismatch, .composerRunning: true
        case .notConnected, .ok: false
        }
    }

    var hasAutoTarget: Bool { library.auto != nil }
    /// Presets and sliders stay still while the camera is being measured.
    var isBusy: Bool { status.isRefocusing || isMeasuring }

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
                    await MainActor.run { self.applied(outcome) }
                }
            case .presetChange:
                await scheduler.change(make, confirmAfter: Self.arrivalConfirm) { outcome in
                    await MainActor.run { self.applied(outcome) }
                } followUp: {
                    await self.restartAutofocus()
                }
            }
        }
    }

    private func applied(_ outcome: ApplyOutcome) {
        Logger.camera.notice("write: \(String(describing: outcome), privacy: .public)")
        status.applied(outcome)
        isUnreachable = connected && outcome == .disconnected
    }

    /// After a preset change the C1 keeps its lens where it was until something moves in front
    /// of it. This makes it focus again at once, with a short blur. Runs inside the camera queue.
    private func restartAutofocus() async {
        guard autofocus, connected else { return }
        let slot = self.slot
        do {
            try await FocusController.restartAutofocus(device: try slot.device(), profile: profile,
                                                       settle: Self.autofocusRestartSettle)
        } catch UVCError.disconnected {
            slot.reset()
            applied(.disconnected)
        } catch {
            applied(.mismatched([.focusAuto]))
        }
    }

    private func deviceChanged(_ isConnected: Bool) {
        let isPluggedIn = isConnected && !connected && hasLaunched
        Logger.camera.notice("\(isPluggedIn ? "plugged in" : isConnected ? "present" : "unplugged", privacy: .public)")
        if isPluggedIn { preview.cameraPluggedIn() }
        if isConnected, !hasSeenCamera {
            preferences.hasSeenCamera = true
            hasSeenCamera = true
        }
        status.connectionChanged(isConnected)
        isUnreachable = false
        slot.reset()
        updatePreview()
        updateIcon()
        stopAuto()
        guard isConnected else { return }
        if isAuto, let auto = library.auto { working = auto.base }
        applyWorking(.arrival)
        startAuto(after: Self.autoArrivalSettle)
    }

    func menuVisibilityChanged(_ visible: Bool) {
        menuVisible = visible
        updatePreview()
        updateIcon()
    }

    /// Facet was opened again from the Finder: with the icon hidden, the only way to reach the menu.
    func showIcon() {
        iconVisible = true
        updateIcon()
    }

    private func updateIcon() {
        iconTask?.cancel()
        iconTask = nil
        if connected { if !iconVisible { iconVisible = true }; return }
        guard !menuVisible, hasSeenCamera else { return }
        iconTask = Task { [weak self] in
            try? await Task.sleep(for: Self.iconDelay)
            if !Task.isCancelled { self?.iconVisible = false }
        }
    }

    private func updatePreview() { preview.setWanted(menuVisible && connected) }

    // MARK: Intents

    func select(_ name: String) {
        guard let preset = library.preset(named: name) else { return }
        stopAuto()
        isAuto = false
        working = preset
        isDirty = false
        mutate { try $0.markUsed(name) }
        applyWorking(.presetChange)
    }

    // MARK: Auto mode

    func selectAuto() {
        guard let auto = library.auto else { return }
        stopAuto()
        status.dismissNotice()
        isAuto = true
        working = auto.base
        isDirty = false
        mutate { try $0.selectAuto() }
        applyWorking(.presetChange)
        startAuto(after: Self.autoSettle)
    }

    /// Measures the face as it looks now, with the current settings, and keeps both as the target.
    func captureAutoTarget() {
        guard connected, preview.state == .live, !isAuto, !isBusy, !composerIsRunning else { return }
        status.dismissNotice()
        isMeasuring = true
        let grabber = preview.grabber, base = working
        Task {
            defer { isMeasuring = false }
            var looks: [Look] = []
            // The last slider move takes up to 0.5 s to show.
            try? await Task.sleep(for: .milliseconds(500))
            for _ in 0..<9 {
                // The menu was closed or the camera unplugged.
                guard preview.state == .live else { return }
                if let look = try? await grabber.faceLook() { looks.append(look) }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard looks.count >= 5, let target = Look.median(of: looks) else {
                post(String(localized: "No face in the image. Face the camera, then try again."))
                return
            }
            logAuto(String(format: "target luma=%.0f warmth=%+.2f", target.luma, target.warmth))
            if mutate({ $0.setAutoTarget(target, base: base) }) {
                post(String(localized: "Target saved. Choose Auto to use it."), isError: false)
            }
        }
    }

    private func startAuto(after delay: Duration) {
        guard isAuto, connected, let auto = library.auto else { return }
        autoRun += 1
        let pilot = AutoPilot(model: self, grabber: preview.grabber, run: autoRun)
        let look = AutoLook(target: auto.target, base: auto.base, profile: profile)
        logAuto(String(format: "start target luma=%.0f warmth=%+.2f", auto.target.luma, auto.target.warmth))
        autoTask = Task {
            try? await Task.sleep(for: delay)
            await AutoLoop.run(look, on: pilot)
        }
    }

    private func stopAuto() {
        autoTask?.cancel()
        autoTask = nil
        autoRun += 1
    }

    /// One correction from the auto loop. Only the changed controls are written: a full preset
    /// change would blur the image to restart the autofocus. Throws to end the loop's round.
    func writeAuto(_ change: [ControlID: Int], run: Int) async throws {
        let slot = self.slot
        let specs = profile.controls.filter { change[$0.id] != nil }
        do {
            try await scheduler.exclusive {
                // Checked and recorded in one go when the write runs, so a preset chosen
                // before or during the write is never altered.
                let accepted = await MainActor.run {
                    guard self.acceptsAuto(run) else { return false }
                    self.working.values.merge(change) { $1 }
                    return true
                }
                guard accepted else { throw CancellationError() }
                for spec in specs { try slot.write(spec, value: change[spec.id]!) }
            }
            logAuto("write " + specs.map { "\($0.id.rawValue)=\(change[$0.id]!)" }.joined(separator: " "))
            writeSucceeded()
        } catch let error as CancellationError {
            throw error
        } catch UVCError.disconnected {
            slot.reset()
            applied(.disconnected)
            throw UVCError.disconnected
        } catch {
            applied(.mismatched(specs.map(\.id)))
            throw error
        }
    }

    /// A write that went through proves the camera answers again after an error.
    private func writeSucceeded() {
        if status.camera == .mismatch || status.camera == .notConnected { applied(.ok) }
    }

    /// Auto rests while the vendor app holds the settings.
    var autoSeesMenu: Bool { menuVisible && !composerIsRunning }

    func isCameraRunningForAuto() -> Bool { !composerIsRunning && CameraActivity.isRunning(modelID: profile.modelID) }

    private func acceptsAuto(_ run: Int) -> Bool { isAuto && run == autoRun && connected && !composerIsRunning }

    func logAuto(_ message: String) { Logger.auto.notice("\(message, privacy: .public)") }

    // MARK: Settings

    /// Live write from a slider. The value goes to the camera and into the working
    /// preset; the saved preset only changes on Save. The write reads the latest value
    /// when it runs, so a fast drag ends on the slider's final position, in a few writes.
    func set(_ id: ControlID, raw: Int) {
        guard let spec = profile.spec(id), !isBusy, !isAuto else { return }
        let value = Conversions.clamp(raw, to: spec)
        guard working.values[id] != value else { return }
        working.values[id] = value
        isDirty = working != library.preset(named: working.name)
        write(spec) { $0.working.values[id] }
    }

    /// 50 or 60 Hz, for this Mac and every preset. Written alone: applying the whole preset would
    /// blur the image to restart the autofocus.
    func setPowerLine(_ value: PowerLine) {
        guard value != powerLine, let spec = profile.spec(.powerLine) else { return }
        preferences.powerLine = value
        powerLine = value
        write(spec) { $0.powerLine.rawValue }
    }

    /// Writes one control through the camera queue, with the value it has by then.
    private func write(_ spec: ControlSpec, _ value: @escaping @MainActor @Sendable (AppModel) -> Int?) {
        guard connected, !composerIsRunning else { return }
        let slot = self.slot
        Task {
            do {
                let wasWritten = try await scheduler.latest(spec.id) {
                    guard let latest = await value(self) else { return }
                    try slot.write(spec, value: latest)
                }
                if wasWritten { writeSucceeded() }
            } catch UVCError.disconnected {
                slot.reset()
                applied(.disconnected)
            } catch {
                applied(.mismatched([spec.id]))
            }
        }
    }

    var autofocus: Bool { value(.focusAuto) != 0 }

    /// Part of the preset. Turning it off puts the lens back on the preset's fixed focus,
    /// so the whole preset is applied rather than the switch alone.
    func setAutofocus(_ on: Bool) {
        guard !isBusy, !isAuto else { return }
        working.values[.focusAuto] = on ? 1 : 0
        isDirty = working != library.preset(named: working.name)
        applyWorking(.presetChange)
    }

    /// Returns false, with a notice, when the file cannot be written.
    @discardableResult
    func saveToCurrent() -> Bool {
        guard mutate({ try $0.update(working) }) else { return false }
        isDirty = false
        return true
    }

    /// Returns false, with a notice, when the name is refused or the file cannot be written.
    func newPreset(named name: String) -> Bool {
        var preset = working
        preset.name = name
        guard mutate({ try $0.add(preset) }), let added = library.presets.last else { return false }
        working = added
        isDirty = false
        mutate { try $0.markUsed(added.name) }
        return true
    }

    /// The working preset is always the last-used one, so after a rename its name is `lastUsed`.
    /// Returns false, with a notice, when it fails.
    func rename(to name: String) -> Bool {
        let old = working.name
        guard mutate({ try $0.rename(old, to: name) }) else { return false }
        working.name = library.lastUsed
        return true
    }

    /// Returns false, with a notice, when it fails.
    func deleteCurrent() -> Bool {
        guard mutate({ try $0.delete(working.name) }) else { return false }
        select(library.lastUsed)
        return true
    }

    func refocus() {
        guard !composerIsRunning, !autofocus, !isAuto, !isMeasuring, status.refocusStarted() else { return }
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
                post(String(localized: "Focus set: \(value)"), isError: false)
            } catch RefocusError.cameraBusy {
                post(String(localized: "Camera busy, try again outside a call."))
            } catch RefocusError.permissionDenied {
                post(String(localized: "Camera access denied. Allow Facet in System Settings › Privacy & Security › Camera."))
            } catch FocusSearchError.noContrast {
                post(String(localized: "Not enough detail to focus. Add light or face the camera, then try again."))
            } catch RefocusError.disconnected, UVCError.disconnected {
                slot.reset()
                applied(.disconnected)
            } catch {
                post(String(localized: "Refocus failed."))
            }
        }
    }

    private func recordFocus(_ value: Int) {
        working.values[.focus] = value
        isDirty = working != library.preset(named: working.name)
    }

    /// Returns once everything queued for the camera has run.
    func finishCameraWork() async { _ = try? await scheduler.exclusive {} }

    func dismissNotice() { status.dismissNotice() }

    private func post(_ text: String, isError: Bool = true) {
        noticeIsError = isError
        status.post(text)
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            post(String(localized: "Could not change the login item."))
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Helpers

    /// Applies a library change and saves it, when there is one. Returns false and shows a message on failure.
    @discardableResult
    private func mutate(_ change: (inout PresetLibrary) throws -> Void) -> Bool {
        var copy = library
        do {
            try change(&copy)
            // Cancel, or the same preset again: nothing to write, so nothing that can fail.
            guard copy != library else { return true }
            try store.save(copy)
            library = copy
            return true
        } catch let error as PresetError {
            post(Self.text(for: error))
        } catch PresetStoreError.blocked {
            post(Self.blockedText)
        } catch {
            post(String(localized: "Could not save presets."))
        }
        return false
    }

    private static var blockedText: String {
        String(localized: "The presets file cannot be read. Facet leaves it as it is and saves nothing. Repair it, then open Facet again.")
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
