// Draws the menu in each of its states, one PNG per state, and checks what the states promise.
import AppKit
import FacetCore
import FacetHardware
import SwiftUI

MainActor.assumeIsolated {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    let light = CommandLine.arguments[2] == "light"
    // The states are shared out between several processes: "1/3" draws every third one, from the second.
    let share = CommandLine.arguments[3].split(separator: "/").map { Int($0)! }
    let only = ProcessInfo.processInfo.environment["ONLY"]
    var rank = -1
    let file = PresetStore.defaultFileURL(), sample = try! Data(contentsOf: file)
    NSApplication.shared.setActivationPolicy(.accessory)
    var failures = 0

    @MainActor func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    @MainActor func check(_ promise: String, _ kept: Bool) {
        if light { return }  // Once is enough.
        print("\(kept ? "ok  " : "FAIL")  \(promise)")
        if !kept { failures += 1 }
    }

    /// A menu of its own for each state, from the same presets.
    @MainActor final class Stage {
        let model: AppModel
        let layout = MenuLayout()
        init(_ sample: Data, at file: URL, setup: FakeCamera.Setup, connected: Bool, locked: Bool, hasSeenCamera: Bool) {
            try! sample.write(to: file)
            if locked { chmod(file.path, 0) }
            FakeCamera.setup = setup
            FakeCamera.setup.isPresent = connected
            let preferences = Preferences(defaults: MemoryDefaults(), region: "BE")
            preferences.hasSeenCamera = hasSeenCamera
            model = AppModel(preferences: preferences)
            model.menuVisibilityChanged(true)
        }
    }

    /// Far outside every screen: nothing appears while it runs.
    @MainActor func open(_ stage: Stage) -> NSWindow {
        let view = NSHostingView(rootView: MenuView(layout: stage.layout).environmentObject(stage.model))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 380, height: 900), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setContentSize(view.fittingSize)
        window.orderBack(nil)
        stage.model.menuVisibilityChanged(true)
        return window
    }

    /// Points from the left, and from the top or, when negative, from the bottom of the menu.
    @MainActor func click(_ x: Double, _ y: Double, in window: NSWindow) {
        window.setContentSize(window.contentView!.fittingSize)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y < 0 ? -y : window.frame.height - y), modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            wait(0.05)
        }
        wait(0.3)
    }

    @MainActor func shot(_ name: String, _ stage: Stage, settle: Double = 0.35, about: Bool = false) {
        let window = open(stage), view = window.contentView!
        if about { wait(0.1); stage.layout.showsAbout = true }  // As in the app: a menu that opens starts without it.
        wait(settle)
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        // SCALE=4 draws twice as fine as a Retina screen, for close-ups.
        let scale = Double(ProcessInfo.processInfo.environment["SCALE"] ?? "") ?? 2
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        image.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: image)
        let file = folder.appendingPathComponent("\(name)-\(light ? "light" : "dark").png")
        try! image.representation(using: .png, properties: [:])!.write(to: file)
        print("\(file.lastPathComponent)  \(Int(view.bounds.width)) x \(String(format: "%g", view.bounds.height)) pt")
        window.close()
    }

    @MainActor func state(_ name: String, setup: FakeCamera.Setup = .init(), connected: Bool = true, presets: Data? = nil, locked: Bool = false,
                          hasSeenCamera: Bool = true, settle: Double = 0.35, about: Bool = false, _ prepare: (Stage) -> Void = { _ in }) {
        if let only, !name.contains(only) { return }
        rank += 1
        guard rank % share[1] == share[0] else { return }
        let stage = Stage(presets ?? sample, at: file, setup: setup, connected: connected, locked: locked, hasSeenCamera: hasSeenCamera)
        stage.layout.light = light
        wait(0.15)
        prepare(stage)
        stage.layout.tools.finish(); stage.layout.graph.finish()  // No wait for the moves.
        shot(name, stage, settle: settle, about: about)
        stage.model.menuVisibilityChanged(false)
        wait(0.12)
    }

    // FILM=<folder> films the menu instead: one image every 1/30 s, for the picture at the top of the README.
    if let film = ProcessInfo.processInfo.environment["FILM"] {
        guard share[0] == 0, !light else { exit(0) }
        let stage = Stage(sample, at: file, setup: .init(), connected: true, locked: false, hasSeenCamera: true)
        let window = open(stage), view = window.contentView!
        wait(1.2)
        let steps: [(Double, @MainActor () -> Void)] = [
            (0.8, { stage.layout.toggleGraph() }), (2.4, { stage.layout.toggleGraph() }), (3.2, { stage.layout.toggleList() }),
            (5.0, { stage.layout.toggleList() }), (5.8, { stage.model.selectAuto() }), (7.4, { stage.model.select("Day") })]
        var next = 0, images: [(Double, NSBitmapImageRep)] = []
        let start = ProcessInfo.processInfo.systemUptime
        for frame in 0..<246 {
            let time = Double(frame) / 30
            while next < steps.count, time >= steps[next].0 { steps[next].1(); next += 1 }
            wait(max(0.001, start + time - ProcessInfo.processInfo.systemUptime))
            window.setContentSize(view.fittingSize)
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            images.append((ProcessInfo.processInfo.systemUptime - start, image))
        }
        for (index, image) in images.enumerated() {
            let name = String(format: "%03d-%05d.png", index, Int(image.0 * 1000))
            try! image.1.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: film).appendingPathComponent(name))
        }
        print("\(images.count) images filmed, the last at \(String(format: "%.2f", images.last!.0)) s")
        exit(0)
    }

    // The four arrangements.
    state("compact") { stage in
        wait(1)
        let before = FakeCamera.writes, start = FakeCamera.value(.powerLine)
        stage.model.setPowerLine(.hz60); wait(0.2)
        check("60 Hz is a single write, and no change to the preset", start == 1 && FakeCamera.value(.powerLine) == 2 && FakeCamera.writes == before + 1 && !stage.model.isDirty)
        stage.model.select("Night"); wait(0.8)
        check("60 Hz stays when the preset changes", FakeCamera.value(.powerLine) == 2 && FakeCamera.value(.brightness) == 130)
        stage.model.select("Day")
    }
    state("histogram") { $0.layout.toggleGraph() }
    state("list") { $0.layout.toggleList() }
    state("list-histogram") { stage in
        let before = FakeCamera.writes
        stage.layout.toggleList(); stage.layout.toggleGraph()
        for control in ControlID.allCases { stage.layout.selected = control }
        stage.layout.selected = .exposure
        stage.layout.light.toggle(); stage.layout.light.toggle()
        wait(0.3)
        check("changing what the menu shows writes nothing to the camera", FakeCamera.writes == before && !stage.model.isDirty)
    }

    // Focus and changes.
    state("focus-auto") { $0.layout.selected = .focus }
    state("focus-manual") { $0.layout.selected = .focus; $0.model.setAutofocus(false) }
    state("list-manual-focus") { $0.layout.toggleList(); $0.model.setAutofocus(false) }
    state("edited") { stage in
        stage.layout.selected = .brightness
        stage.model.set(.brightness, raw: 150)
        check("a change is written to the camera", { wait(0.2); return FakeCamera.writes > 0 }() && stage.model.isDirty)
        stage.model.select(stage.model.working.name)
        check("Cancel gives the preset back", stage.model.value(.brightness) == 110 && !stage.model.isDirty)
        stage.model.set(.brightness, raw: 150)
        stage.model.saveToCurrent()
        check("Save keeps the change", stage.model.library.preset(named: "Day")?.values[.brightness] == 150 && !stage.model.isDirty)
        stage.model.set(.brightness, raw: 170)
    }
    state("refocusing", settle: 0.25) { $0.layout.selected = .focus; $0.model.setAutofocus(false); wait(0.5); $0.model.refocus() }

    // Auto.
    state("auto") { stage in
        stage.model.selectAuto()
        let before = stage.model.working
        stage.model.set(.brightness, raw: 200)
        check("Auto locks the settings", stage.model.working == before && !stage.model.canAdjust)
    }
    state("auto-unsaved") { stage in
        let model = stage.model, window = open(stage)
        @MainActor func stored() -> Int? { model.library.preset(named: "Day")?.values[.brightness] }
        @MainActor func auto() { click(266, 333, in: window) }
        @MainActor func answer(_ x: Double) { click(x, -32, in: window) }
        wait(0.3)
        auto()
        check("without unsaved changes Auto starts at once", model.isAuto && stage.layout.prompt == nil)
        auto()
        model.set(.brightness, raw: 150)
        auto()
        check("Auto asks before dropping unsaved changes", stage.layout.prompt == .leave(for: nil) && !model.isAuto && model.value(.brightness) == 150)
        answer(180)
        check("Cancel stays on the preset and keeps the changes", stage.layout.prompt == nil && !model.isAuto && model.isDirty && model.value(.brightness) == 150)
        auto(); answer(262)
        check("No goes to Auto without saving", stage.layout.prompt == nil && model.isAuto && stored() == 110)
        auto()
        check("Auto again gives the saved preset back", !model.isAuto && !model.isDirty && model.value(.brightness) == 110)
        model.set(.brightness, raw: 150)
        let home = file.deletingLastPathComponent().path
        chmod(home, 0o500)
        auto(); answer(335)
        chmod(home, 0o700)
        check("a failed save stays on the question and says so", stage.layout.prompt == .leave(for: nil) && !model.isAuto && model.isDirty && model.noticeIsError)
        answer(335)
        check("Save keeps the changes, then goes to Auto", stage.layout.prompt == nil && model.isAuto && stored() == 150)
        auto()
        // The same question before another preset, chosen in the preset menu.
        model.set(.brightness, raw: 170)
        stage.layout.ask(.leave(for: "Night")); wait(0.1); answer(180)
        check("Cancel does not change preset", stage.layout.prompt == nil && model.working.name == "Day" && model.isDirty && model.value(.brightness) == 170)
        stage.layout.ask(.leave(for: "Night")); wait(0.1); answer(262)
        check("No changes preset without saving", stage.layout.prompt == nil && model.working.name == "Night" && model.value(.brightness) == 130 && !model.isDirty && stored() == 150)
        model.select("Day"); model.set(.brightness, raw: 170)
        stage.layout.ask(.leave(for: "Night")); wait(0.1); answer(335)
        check("Save keeps the changes, then changes preset", stage.layout.prompt == nil && model.working.name == "Night" && !model.isDirty && stored() == 170)
        model.select("Day"); model.set(.brightness, raw: 150)
        auto()
        window.close()
    }
    state("auto-list") { $0.model.selectAuto(); $0.layout.toggleList() }
    let withoutTarget: Data = {
        var json = try! JSONSerialization.jsonObject(with: sample) as! [String: Any]
        json["auto"] = nil
        return try! JSONSerialization.data(withJSONObject: json)
    }()
    state("no-target", presets: withoutTarget)
    state("measuring", presets: withoutTarget, settle: 0.4) { wait(0.3); $0.model.captureAutoTarget() }
    state("target-saved", presets: withoutTarget) { stage in
        wait(0.3); stage.model.captureAutoTarget(); wait(2.2)
        check("the target is kept", stage.model.hasAutoTarget && !stage.model.noticeIsError)
    }
    state("no-face", setup: .init(hasFace: false), presets: withoutTarget) { stage in
        wait(0.3); stage.model.captureAutoTarget(); wait(2.2)
        check("without a face there is no target", !stage.model.hasAutoTarget && stage.model.noticeIsError)
    }

    // Camera troubles.
    state("refused", setup: .init(refused: [.contrast])) { stage in
        stage.model.set(.brightness, raw: 150)
        stage.model.set(.contrast, raw: 60)
        stage.model.applyWorking(.presetChange); wait(0.8)
        check("a refused setting raises the alert", stage.model.status.camera == .mismatch && stage.model.needsAttention)
        FakeCamera.setup.refused = []
        stage.model.applyWorking(.presetChange); wait(0.8)
        check("Reapply clears it and keeps the changes", stage.model.status.camera == .ok && stage.model.isDirty && stage.model.value(.brightness) == 150)
        FakeCamera.setup.refused = [.contrast]
        stage.model.set(.contrast, raw: 70); stage.model.applyWorking(.presetChange); wait(0.8)
    }
    state("unreachable") { stage in
        FakeCamera.setup.isSilent = true
        DeviceMonitor.current!.onChange(true)
        stage.model.applyWorking(.presetChange); wait(0.8)
        check("a silent camera is announced", stage.model.isUnreachable)
    }
    state("composer") { stage in
        wait(0.2); stage.model.status.composerBlocking()
        check("Composer locks the settings", !stage.model.canAdjust)
    }
    state("denied", setup: .init(video: .denied))
    state("no-image", setup: .init(video: .busy))
    state("starting", setup: .init(video: .starting))
    /// Whether the icon is still there once the menu has been closed for longer than its delay.
    @MainActor func iconStays(_ stage: Stage) -> Bool {
        if light { return true }  // No check, so no wait.
        stage.model.menuVisibilityChanged(false)
        wait(Double(AppModel.iconDelay.components.seconds) + 0.5)
        return stage.model.iconVisible
    }
    state("first-launch", connected: false, hasSeenCamera: false) { stage in
        check("the icon stays until a C1 is plugged in for the first time", iconStays(stage))
    }
    state("disconnected", connected: false) { stage in
        check("once a C1 has been seen, the icon leaves without it", !iconStays(stage))
        stage.model.showIcon()
        check("opening Facet again shows the icon", stage.model.iconVisible)
    }
    state("plugged-in", connected: false, hasSeenCamera: false) { stage in
        DeviceMonitor.current!.onChange(true); wait(1)
        check("a camera just plugged in is not opened while it boots", stage.model.preview.state == .booting)
        check("the first C1 is remembered", stage.model.hasSeenCamera)
    }

    // Presets.
    state("new-preset") { $0.layout.ask(.new, name: "Studio") }
    state("rename-refused") { stage in
        stage.layout.ask(.rename, name: "Night")
        check("a name in use is refused", !stage.model.rename(to: "Night") && stage.model.noticeIsError && stage.model.working.name == "Day")
    }
    state("delete") { $0.layout.ask(.delete) }
    state("long-name") { stage in
        check("a new preset is created", stage.model.newPreset(named: "Visioconférence du soir avec la lampe du bureau"))
        stage.model.set(.exposure, raw: 12)
    }
    state("not-saved") { stage in
        let home = file.deletingLastPathComponent().path
        chmod(home, 0o500)
        stage.model.set(.brightness, raw: 150)
        stage.model.saveToCurrent()
        chmod(home, 0o700)
        check("a failed save keeps the change and says so", stage.model.isDirty && stage.model.noticeIsError)
    }

    state("presets-blocked", locked: true) { stage in
        let model = stage.model
        check("a presets file that cannot be read is announced", model.noticeIsError && model.status.notice != nil)
        model.dismissNotice()
        model.set(.brightness, raw: 150); model.select(model.working.name)
        check("Cancel still works, without a message", !model.isDirty && model.status.notice == nil)
        let refused = !model.newPreset(named: "Studio") && model.noticeIsError && model.library.presets.count == 1
        chmod(file.path, 0o600)
        model.set(.brightness, raw: 150)
        check("the file is never replaced, even repaired meanwhile", refused && !model.saveToCurrent() && (try? Data(contentsOf: file)) == sample)
    }

    // About, in place of the menu.
    state("about", about: true)

    // The rest.
    state("room", setup: .init(scene: .room))
    state("backlight", setup: .init(scene: .backlight))
    state("backlight-histogram", setup: .init(scene: .backlight)) { $0.layout.toggleGraph() }
    MenuMetrics.screenMargin = (NSScreen.main?.visibleFrame.height ?? 758) - 560
    state("short-screen") { $0.layout.toggleList(); $0.layout.toggleGraph() }

    exit(failures == 0 ? 0 : 1)
}
