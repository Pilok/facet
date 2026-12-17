import AppKit
import Foundation
import IOKit
import IOKit.usb
import FacetCore

/// Reports camera arrival and removal, and re-reports presence after the Mac wakes.
/// Callbacks run on the main run loop.
@MainActor
public final class DeviceMonitor {
    private let profile: DeviceProfile
    private let onChange: @MainActor (Bool) -> Void
    private var port: IONotificationPortRef?
    private var arrivedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
    private var wakeObserver: NSObjectProtocol?

    public init(profile: DeviceProfile, onChange: @escaping @MainActor (Bool) -> Void) {
        self.profile = profile
        self.onChange = onChange
    }

    public var isPresent: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching())
        defer { if service != 0 { IOObjectRelease(service) } }
        return service != 0
    }

    public func start() {
        guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matching(), { refcon, iterator in
            let monitor = Unmanaged<DeviceMonitor>.fromOpaque(refcon!).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.drain(iterator, connected: true) }
        }, refcon, &arrivedIterator)
        IOServiceAddMatchingNotification(port, kIOTerminatedNotification, matching(), { refcon, iterator in
            let monitor = Unmanaged<DeviceMonitor>.fromOpaque(refcon!).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.drain(iterator, connected: false) }
        }, refcon, &removedIterator)

        // Draining arms the notifications; an already-connected camera reports as an arrival.
        drain(arrivedIterator, connected: true)
        drain(removedIterator, connected: false, report: false)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPresent else { return }
                self.onChange(true)
            }
        }
    }

    public func stop() {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        if arrivedIterator != 0 { IOObjectRelease(arrivedIterator); arrivedIterator = 0 }
        if removedIterator != 0 { IOObjectRelease(removedIterator); removedIterator = 0 }
        if let port { IONotificationPortDestroy(port) }
        port = nil
    }

    private func matching() -> CFDictionary {
        let dict = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        dict["idVendor"] = profile.vendorID
        dict["idProduct"] = profile.productID
        return dict
    }

    private func drain(_ iterator: io_iterator_t, connected: Bool, report: Bool = true) {
        var any = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
            any = true
        }
        if any && report { onChange(connected) }
    }
}
