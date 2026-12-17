/// Identifies a camera setting Facet knows how to drive.
public enum ControlID: String, Codable, CaseIterable, Sendable {
    case exposure, brightness, contrast, saturation, sharpness, whiteBalance, powerLine, focus
}

/// The two UVC unit kinds Facet talks to. Extension units are deliberately absent.
public enum UVCUnitKind: Sendable {
    case cameraTerminal, processingUnit
}

/// One UVC control: where it lives on the device and which raw values it accepts.
public struct ControlSpec: Sendable, Equatable {
    public let id: ControlID
    public let unit: UVCUnitKind
    public let unitID: UInt8
    /// UVC control selector code (UVC 1.1 tables), never a bmControls bit index.
    public let selector: UInt8
    /// Payload length in bytes.
    public let length: Int
    public let range: ClosedRange<Int>
    /// Value used for the first preset created on first launch.
    public let seed: Int

    public init(id: ControlID, unit: UVCUnitKind, unitID: UInt8, selector: UInt8, length: Int, range: ClosedRange<Int>, seed: Int) {
        self.id = id
        self.unit = unit
        self.unitID = unitID
        self.selector = selector
        self.length = length
        self.range = range
        self.seed = seed
    }
}

/// USB identity and control table of a supported camera.
public struct DeviceProfile: Sendable {
    public let name: String
    public let vendorID: Int
    public let productID: Int
    public let videoControlInterface: UInt8
    public let controls: [ControlSpec]

    public init(name: String, vendorID: Int, productID: Int, videoControlInterface: UInt8, controls: [ControlSpec]) {
        self.name = name
        self.vendorID = vendorID
        self.productID = productID
        self.videoControlInterface = videoControlInterface
        self.controls = controls
    }

    public func spec(_ id: ControlID) -> ControlSpec? {
        controls.first { $0.id == id }
    }
}

extension DeviceProfile {
    private static let cameraTerminalID: UInt8 = 1
    private static let processingUnitID: UInt8 = 3
    // Unit 4 on the Opal C1 is a vendor Extension Unit. Facet never addresses it.

    /// Opal C1, measured on hardware (see docs/uvc-control-map.md).
    /// Sharpness is not listed until its range has been measured on the device.
    public static let opalC1 = DeviceProfile(
        name: "Opal C1",
        vendorID: 0x03E7,
        productID: 0xF63D,
        videoControlInterface: 1,
        controls: [
            pu(.exposure, selector: 0x01, length: 2, range: 0...18, seed: 16),       // Backlight Compensation
            pu(.brightness, selector: 0x02, length: 2, range: 0...255, seed: 145),   // Brightness
            pu(.contrast, selector: 0x03, length: 2, range: 0...100, seed: 50),      // Contrast
            pu(.saturation, selector: 0x07, length: 2, range: 0...100, seed: 55),    // Saturation
            pu(.whiteBalance, selector: 0x0A, length: 2, range: 2810...6500, seed: 3600), // White Balance Temperature
            pu(.powerLine, selector: 0x05, length: 1, range: 0...2, seed: 1),        // Power Line Frequency (1 = 50 Hz)
            ControlSpec(id: .focus, unit: .cameraTerminal, unitID: cameraTerminalID, selector: 0x06, length: 2, range: 0...255, seed: 146), // Focus Absolute
        ]
    )

    private static func pu(_ id: ControlID, selector: UInt8, length: Int, range: ClosedRange<Int>, seed: Int) -> ControlSpec {
        ControlSpec(id: id, unit: .processingUnit, unitID: processingUnitID, selector: selector, length: length, range: range, seed: seed)
    }
}
