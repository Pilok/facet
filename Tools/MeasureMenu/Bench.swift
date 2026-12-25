// Opens the real menu of the real app, with the fake camera of `Tools/RenderMenu`, and measures its window
// while the parts move. Never part of the app: opening the menu takes a private method of AppKit.
import AppKit
import FacetCore
import FacetHardware
import SwiftUI

/// Added by the script behind a line of the menu, to know where it is.
struct Marker: NSViewRepresentable {
    let name: String
    init(_ name: String) { self.name = name }
    func makeNSView(context: Context) -> NSView { let view = NSView(); Bench.markers[name] = view; return view }
    func updateNSView(_ view: NSView, context: Context) {}
}

extension View {
    /// Behind a locked screen the window is never the active one, and a gesture ignores a click there.
    @ViewBuilder func evenIfInactive() -> some View {
        if #available(macOS 15, *) { allowsWindowActivationEvents(true) } else { self }
    }
}

extension AppDelegate {
    @objc func applicationDidFinishLaunching(_ note: Notification) {
        // The menu must never stay open, whatever happens.
        DispatchQueue.global().asyncAfter(deadline: .now() + 45) { print("FAIL  stopped after 45 s"); fflush(stdout); exit(2) }
        Task { await Bench.run() }
    }
}

@MainActor enum Bench {
    static let layout = MenuLayout()
    static let preferences = Preferences(defaults: MemoryDefaults(), region: "BE")
    static var markers: [String: NSView] = [:]
    private static var failures = 0
    private static var pullDown: NSMenu?
    private static var titles: [String] = []
    private static var csv = "look,sequence,time_ms,window_height_pt,window_top_pt,content_height_pt,header_pt,image_top_pt,image_bottom_pt,preset_row_pt\n"

    private static var model: AppModel { AppDelegate.model! }
    private static var window: NSWindow? { NSApp.windows.first { $0.className.contains("MenuBarExtraWindow") && $0.isVisible } }

    // MARK: Tools

    private static func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    private static func check(_ promise: String, _ kept: Bool, _ detail: String = "") {
        print("\(kept ? "ok  " : "FAIL")  \(promise)\(detail.isEmpty ? "" : "  (\(detail))")")
        if !kept { failures += 1 }
    }

    private static func openMenu() async {
        guard let owner = NSApp.windows.first(where: { $0.responds(to: Selector(("statusItem"))) }),
              let item = owner.value(forKey: "statusItem") as? NSObject else { return check("the menu opens", false) }
        item.perform(Selector(("_requestExpandedInterfaceSession")))
        await wait(700)
        // Behind a locked screen the window counts as hidden: tell the app it is open.
        model.menuVisibilityChanged(true)
        await wait(400)
    }

    private struct Sample { let time, height, top, content, header, imageTop, imageBottom, presets: Double }

    /// Distances from the top of the window, in points.
    private static func sample(at time: Double) -> Sample? {
        guard let window else { return nil }
        let preview = find("MirroredLayerView", in: window.contentView!)
        func rect(_ view: NSView?) -> NSRect { view.map { window.convertToScreen($0.convert($0.bounds, to: nil)) } ?? .zero }
        let top = window.frame.maxY, image = rect(preview)
        return Sample(time: time, height: window.frame.height, top: top, content: rect(markers["panel"]).height, header: top - rect(markers["header"]).maxY,
                      imageTop: top - image.maxY, imageBottom: top - image.minY, presets: top - rect(markers["presets"]).maxY)
    }

    private static func find(_ name: String, in view: NSView) -> NSView? {
        view.className.contains(name) ? view : view.subviews.lazy.compactMap { find(name, in: $0) }.first
    }

    /// Runs the steps at their time (in ms) and measures right after each image is handed to the screen,
    /// so that a line out of place for a single image is seen.
    private static func film(_ name: String, for length: Double, _ steps: [(Double, @MainActor () -> Void)]) async -> [Sample] {
        var samples: [Sample] = [], next = 0
        let start = CACurrentMediaTime(), look = layout.light ? "light" : "dark"
        let afterCoreAnimation = 2_000_001
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, afterCoreAnimation) { _, _ in
            MainActor.assumeIsolated { if let sample = sample(at: (CACurrentMediaTime() - start) * 1000) { samples.append(sample) } }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        await withCheckedContinuation { done in
            let clock = Timer(timeInterval: 1 / 120, repeats: true) { clock in
                let isOver = MainActor.assumeIsolated {
                    let time = (CACurrentMediaTime() - start) * 1000
                    while next < steps.count, time >= steps[next].0 { steps[next].1(); next += 1 }
                    return time > length
                }
                if isOver { clock.invalidate(); done.resume() }
            }
            RunLoop.main.add(clock, forMode: .common)
        }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        for s in samples {
            csv += "\(look),\(name)," + [s.time, s.height, s.top, s.content, s.header, s.imageTop, s.imageBottom, s.presets].map { String(format: "%.3f", $0) }.joined(separator: ",") + "\n"
        }
        return samples
    }

    private static func spread(_ values: [Double]) -> Double { (values.max() ?? .infinity) - (values.min() ?? 0) }

    /// What must not move during a sequence. The preset row follows the histogram, and nothing else.
    private static func judge(_ name: String, _ samples: [Sample], end: Double, presetsStay: Bool) {
        let look = layout.light ? "light" : "dark", heights = Set(samples.map(\.height)).count
        let still = [samples.map(\.top), samples.map(\.header), samples.map(\.imageTop), samples.map(\.imageBottom)].map(spread).max()!
        let gap = samples.map { abs($0.height - $0.content) }.max() ?? .infinity
        let presets = spread(samples.map(\.presets))
        check("\(look), \(name): top, F and image stay still", still < 0.01, String(format: "%.2f pt over %d images, %d heights", still, samples.count, heights))
        check("\(look), \(name): the window is as tall as its content", gap < 0.01, String(format: "gap %.2f pt", gap))
        if presetsStay { check("\(look), \(name): the preset row stays still", presets < 0.01, String(format: "%.2f pt", presets)) }
        check("\(look), \(name): ends at \(Int(end)) pt", samples.last?.height == end, "\(samples.last?.height ?? 0)")
    }

    // MARK: Input, sent to this app's own window

    private static func press(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
        await wait(250)
    }

    /// Points from the top left of the menu. More than one point makes a drag.
    private static func click(_ path: (Double, Double)...) async {
        func send(_ type: NSEvent.EventType, _ point: (Double, Double)) async {
            guard let window, let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: point.0, y: window.frame.height - point.1), modifierFlags: [],
                                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
            await wait(30)
        }
        await send(.leftMouseDown, path[0])
        for point in path.dropFirst() { await send(.leftMouseDragged, point) }
        await send(.leftMouseUp, path.last!)
        await wait(450)
    }

    /// Chooses in a pull-down menu or one of its submenus, then closes it. Returns the titles it had.
    @discardableResult
    private static func choose(_ title: String, in button: (Double, Double)) async -> [String] {
        pullDown = nil
        titles = []
        let opened = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated { pullDown = pullDown ?? object as? NSMenu }
        }
        // An open menu holds everything but the timers of the common modes.
        let clock = Timer(timeInterval: 0.2, repeats: true) { clock in
            MainActor.assumeIsolated {
                guard let open = pullDown else { return }
                for menu in [open] + open.items.compactMap(\.submenu) {
                    menu.update()
                    titles += menu.items.filter { !$0.isSeparatorItem }.map { ($0.state == .on ? "✓" : "") + $0.title }
                    if let index = menu.items.firstIndex(where: { $0.title == title }) { menu.performActionForItem(at: index) }
                }
                open.cancelTrackingWithoutAnimation()
            }
            clock.invalidate()
        }
        RunLoop.main.add(clock, forMode: .common)
        await click(button)
        clock.invalidate()
        NotificationCenter.default.removeObserver(opened)
        await wait(300)
        return titles
    }

    // MARK: Run

    static func run() async {
        setbuf(stdout, nil)
        await wait(400)
        await openMenu()
        guard window != nil else { check("the menu opens", false); return finish() }
        for light in [false, true] {
            layout.light = light
            await wait(300)
            await measure()
        }
        layout.light = false
        await wait(300)
        await use()
        finish()
    }

    private static func measure() async {
        let list: @MainActor () -> Void = { layout.toggleList() }, graph: @MainActor () -> Void = { layout.toggleGraph() }
        judge("list", await film("list", for: 800, [(50, list), (450, list)]), end: 485, presetsStay: true)
        judge("graph", await film("graph", for: 850, [(50, graph), (480, graph)]), end: 485, presetsStay: false)
        judge("both", await film("both", for: 1000, [(50, list), (140, graph), (550, graph), (620, list)]), end: 485, presetsStay: false)
        judge("list turned back at 90 ms", await film("list-back", for: 500, [(50, list), (140, list)]), end: 485, presetsStay: true)
        judge("graph turned back at 90 ms", await film("graph-back", for: 500, [(50, graph), (140, graph)]), end: 485, presetsStay: false)
        judge("seven clicks", await film("clicks", for: 1000, (0..<7).map { (50 + 60 * Double($0), list) }), end: 642, presetsStay: true)
        layout.toggleList()
        await wait(400)
    }

    private static func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    private static func use() async {
        let height = { window?.frame.height ?? 0 }
        let cpu = processorTime()
        await wait(2000)
        let load = (processorTime() - cpu) / 2 * 100
        check("open and at rest, with ten histograms a second, the menu is quiet", load < 10, String(format: "%.1f %% of a core", load))
        await click((340, 332))
        check("a click opens the list", layout.showsList && height() == 642, "\(height()) pt")
        await click((340, 332))
        check("a click closes it", !layout.showsList && height() == 485, "\(height()) pt")
        await click((190, 270))
        check("a click enlarges the histogram", layout.showsGraph && height() == 557, "\(height()) pt")
        await click((190, 290))
        check("a click reduces it", !layout.showsGraph && height() == 485, "\(height()) pt")
        await click((92, 380))
        check("a click chooses a setting", layout.selected == .brightness)
        let before = model.value(.brightness), header = sample(at: 0)?.header
        await click((190, 459), (230, 459), (300, 459))
        check("dragging the scale changes the setting", model.value(.brightness) > before && model.isDirty, "\(before) to \(model.value(.brightness))")
        check("Cancel and Save, added during the drag, leave the F still", height() == 536 && sample(at: 0)?.header == header, "\(height()) pt")
        let dragged = model.value(.brightness)
        await press("\u{F703}", code: 124, [.numericPad, .function])
        check("the right arrow adds one", model.value(.brightness) == dragged + 1, "\(model.value(.brightness))")
        check("unsaved changes add Cancel and Save", height() == 536, "\(height()) pt")
        await press("s", code: 1, .command)
        check("Command-S saves", !model.isDirty && height() == 485, "\(height()) pt")

        layout.ask(.rename, name: "Night")
        await wait(300)
        check("a name can be typed at once", window?.firstResponder is NSTextView)
        await press("\r", code: 36)
        check("Return confirms, a name in use keeps the question", layout.prompt == .rename && model.noticeIsError && model.status.notice != nil)
        await press("\u{1B}", code: 53)
        check("Escape cancels the name and leaves the menu open", layout.prompt == nil && model.status.notice == nil && window != nil)
        layout.ask(.delete)
        await wait(300)
        await press("\u{1B}", code: 53)
        check("Escape cancels a deletion and leaves the menu open", layout.prompt == nil && model.library.presets.count == 2 && window != nil)

        layout.ask(.delete)
        await wait(300)
        layout.ask(.rename, name: "Night")
        await wait(300)
        check("a name asked right after a deletion can be typed at once", window?.firstResponder is NSTextView)
        layout.endPrompt()
        await wait(300)

        // Auto drops unsaved changes: it asks first.
        let kept = model.value(.brightness), auto = (266.0, 333.0)
        func stored() -> Int? { model.library.preset(named: "Day")?.values[.brightness] }
        await click((300, 459), (260, 459), (230, 459))
        let changed = model.value(.brightness)
        await click(auto)
        check("Auto asks before dropping unsaved changes", layout.prompt == .leave(for: nil) && !model.isAuto && model.value(.brightness) == changed && changed != kept, "\(height()) pt")
        await press("\u{1B}", code: 53)
        check("Escape stays on the preset, changes kept", layout.prompt == nil && !model.isAuto && model.isDirty && model.value(.brightness) == changed && height() == 536)
        await click(auto)
        await click((262, height() - 32))
        check("No goes to Auto without saving", layout.prompt == nil && model.isAuto && stored() == kept)
        await click(auto)
        check("a second click on Auto gives the preset back", !model.isAuto && !model.isDirty && model.value(.brightness) == kept)

        await click((300, 459), (260, 459), (230, 459))
        await choose("Night", in: (62, 333))
        check("another preset asks too", layout.prompt == .leave(for: "Night") && model.working.name == "Day" && model.value(.brightness) == changed, "\(height()) pt")
        await click((262, height() - 32))
        check("No changes preset without saving", layout.prompt == nil && model.working.name == "Night" && stored() == kept)
        await choose("Day", in: (62, 333))
        check("without unsaved changes the preset changes at once", layout.prompt == nil && model.working.name == "Day" && height() == 485, "\(height()) pt")

        // In a submenu of the grid menu, which the renders cannot show.
        let grid = (347.0, 25.0)
        model.setPowerLine(.hz50)
        await wait(200)
        let offered = await choose("60 Hz", in: grid)
        check("the grid menu offers 50 and 60 Hz", offered.contains("✓50 Hz") && offered.contains("60 Hz"), offered.joined(separator: ", "))
        check("60 Hz goes to the camera and leaves the preset alone", model.powerLine == .hz60 && FakeCamera.value(.powerLine) == 2 && !model.isDirty)
        await choose("50 Hz", in: grid)
        check("and back to 50 Hz", model.powerLine == .hz50 && FakeCamera.value(.powerLine) == 1)
        await choose(NSLocalizedString("About Facet", comment: ""), in: grid)
        check("About takes the place of the whole menu", layout.showsAbout && find("MirroredLayerView", in: window!.contentView!) == nil && height() == 516, "\(height()) pt")
        await press("\u{1B}", code: 53)
        check("Escape closes About and gives the menu back", !layout.showsAbout && window != nil && height() == 485, "\(height()) pt")

        DeviceMonitor.current!.onChange(false)
        await wait(700)
        check("without the camera the menu shrinks", height() == 214, "\(height()) pt")
        DeviceMonitor.current!.onChange(true)
        await wait(700)
        check("with the camera back it grows again", height() == 485, "\(height()) pt")
        finish(quit: false)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            print("ok    Command-Q quits"); fflush(stdout); exit(MainActor.assumeIsolated { failures == 0 ? 0 : 1 })
        }
        await press("q", code: 12, .command)
        await wait(3000)
        check("Command-Q quits", false)
    }

    private static func finish(quit: Bool = true) {
        try? csv.write(toFile: ProcessInfo.processInfo.environment["MEASURES"] ?? "/dev/null", atomically: true, encoding: .utf8)
        if quit { exit(failures == 0 ? 0 : 1) }
    }
}
