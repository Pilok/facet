// Draws the menu in its main states and writes one PNG per state.
import AppKit
import FacetHardware
import SwiftUI

MainActor.assumeIsolated {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    let dark = CommandLine.arguments[2] == "dark"
    NSApplication.shared.setActivationPolicy(.accessory)
    let model = AppModel()

    @MainActor func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    @MainActor func shot(_ name: String) {
        // Far outside every screen: nothing appears while it runs.
        let view = NSHostingView(rootView: MenuView().environmentObject(model).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 900), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        window.orderBack(nil)
        model.menuVisibilityChanged(true)
        wait(0.8)
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        let file = folder.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
        try! image.representation(using: .png, properties: [:])!.write(to: file)
        print("\(file.lastPathComponent)  \(Int(view.bounds.width)) x \(Int(view.bounds.height)) pt")
        window.orderOut(nil)
    }

    DeviceMonitor.current!.onChange(true)
    wait(1)
    shot("connected")
    model.set(.brightness, raw: 150)
    model.setAutofocus(false)
    shot("edited-fixed-focus")
    model.selectAuto()
    shot("auto")
    model.select("Day")
    DeviceMonitor.current!.onChange(false)
    shot("disconnected")
    exit(0)
}
