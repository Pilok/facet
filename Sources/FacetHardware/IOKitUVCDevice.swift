import Foundation
import IOKit
import IOKit.usb
import FacetCore

/// UVC control access over the USB control pipe (class-specific GET_CUR / SET_CUR).
/// Needs no camera permission: it never touches the video stream.
public final class IOKitUVCDevice: UVCDevice, @unchecked Sendable {
    private static var userClientType: CFUUID { CFUUIDCreateFromString(nil, "9dc7b780-9ec0-11d4-a54f-000a27052861" as CFString)! }
    private static var plugInInterface: CFUUID { CFUUIDCreateFromString(nil, "C244E858-109C-11D4-91D4-0050E4C6426F" as CFString)! }
    private static var deviceInterface: CFUUID { CFUUIDCreateFromString(nil, "5c8187d0-9ef3-11d4-8b45-000a27052861" as CFString)! }

    private static let getCur: UInt8 = 0x81
    private static let setCur: UInt8 = 0x01
    private static let extensionUnitID: UInt8 = 4

    private let lock = NSLock()
    private let plugIn: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>
    private let device: UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface>?>
    private let interfaceNumber: UInt8

    private init(plugIn: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>,
                 device: UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface>?>,
                 interfaceNumber: UInt8) {
        self.plugIn = plugIn
        self.device = device
        self.interfaceNumber = interfaceNumber
    }

    deinit {
        _ = device.pointee?.pointee.Release(device)
        IODestroyPlugInInterface(plugIn)
    }

    /// Opens the first connected device matching the profile's USB ids.
    public static func open(profile: DeviceProfile) throws -> IOKitUVCDevice {
        let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        matching["idVendor"] = profile.vendorID
        matching["idProduct"] = profile.productID
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { throw UVCError.disconnected }
        defer { IOObjectRelease(service) }

        var plugIn: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        let kr = IOCreatePlugInInterfaceForService(service, userClientType, plugInInterface, &plugIn, &score)
        guard kr == KERN_SUCCESS, let plugIn, let vtable = plugIn.pointee?.pointee else {
            throw map(kr == KERN_SUCCESS ? kIOReturnError : kr)
        }
        var raw: LPVOID?
        let qr = vtable.QueryInterface(plugIn, CFUUIDGetUUIDBytes(deviceInterface), &raw)
        guard qr == S_OK, let raw else {
            IODestroyPlugInInterface(plugIn)
            throw UVCError.unsupported
        }
        let device = raw.assumingMemoryBound(to: UnsafeMutablePointer<IOUSBDeviceInterface>?.self)
        return IOKitUVCDevice(plugIn: plugIn, device: device, interfaceNumber: profile.videoControlInterface)
    }

    public func read(_ spec: ControlSpec) throws -> Int {
        var buffer = [UInt8](repeating: 0, count: spec.length)
        let done = try request(spec, type: 0xA1, request: Self.getCur, buffer: &buffer)
        var value = 0
        for i in 0..<done { value |= Int(buffer[i]) << (8 * i) }
        if spec.range.lowerBound < 0, spec.length == 2, value > 0x7FFF { value -= 0x10000 }
        return value
    }

    public func write(_ spec: ControlSpec, value: Int) throws {
        var buffer = (0..<spec.length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        _ = try request(spec, type: 0x21, request: Self.setCur, buffer: &buffer)
    }

    private func request(_ spec: ControlSpec, type: UInt8, request: UInt8, buffer: inout [UInt8]) throws -> Int {
        // Hard guard: the vendor extension unit is never addressed.
        guard spec.unitID != Self.extensionUnitID else { throw UVCError.unsupported }
        let wValue = UInt16(spec.selector) << 8
        let wIndex = UInt16(spec.unitID) << 8 | UInt16(interfaceNumber)
        return try lock.withLock {
            guard let vtable = device.pointee?.pointee else { throw UVCError.disconnected }
            let (kr, done) = buffer.withUnsafeMutableBytes { bytes -> (IOReturn, Int) in
                var req = IOUSBDevRequest(bmRequestType: type, bRequest: request, wValue: wValue, wIndex: wIndex,
                                          wLength: UInt16(bytes.count), pData: bytes.baseAddress, wLenDone: 0)
                let kr = vtable.DeviceRequest(device, &req)
                return (kr, Int(req.wLenDone))
            }
            guard kr == kIOReturnSuccess else { throw Self.map(kr) }
            return done
        }
    }

    static func map(_ kr: IOReturn) -> UVCError {
        switch kr {
        case kIOReturnNoDevice, kIOReturnNotResponding, kIOReturnNotAttached, kIOReturnAborted, kIOReturnOffline:
            return .disconnected
        default:
            return .requestFailed(kr)
        }
    }
}
