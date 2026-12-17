/// Raw access to a camera's UVC controls. Implemented over IOKit in FacetHardware.
public protocol UVCDevice: AnyObject, Sendable {
    func read(_ spec: ControlSpec) throws -> Int
    func write(_ spec: ControlSpec, value: Int) throws
}

public enum UVCError: Error, Equatable {
    /// The camera is gone (unplugged or not responding).
    case disconnected
    /// The camera rejected a control request (IOReturn code).
    case requestFailed(Int32)
    /// The control or device is not supported.
    case unsupported
}
