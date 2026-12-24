/// Identifies a camera setting Facet knows how to drive.
public enum ControlID: String, Codable, CaseIterable, Sendable {
    case exposure, brightness, contrast, saturation, sharpness, whiteBalance, powerLine, focus
    /// Auto modes. Each one, while on, makes the camera refuse writes to its manual control.
    case whiteBalanceAuto, focusAuto
}

/// The two UVC unit kinds Facet talks to. Extension units are deliberately absent.
public enum UVCUnitKind: Sendable {
    case cameraTerminal, processingUnit

    /// The last check before a request leaves for the camera, whatever the profile says: Camera
    /// Terminal 1 and Processing Unit 3, nothing else. Unit 4 of the C1 is a vendor Extension Unit.
    public static func isReachable(_ unitID: UInt8) -> Bool { unitID == 1 || unitID == 3 }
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
    /// Written on every apply, with the seed when the preset has no value.
    /// For settings the camera resets at power-up and the user never sees.
    public let alwaysApplied: Bool
    /// Auto mode that must be off (0) for this control to accept writes.
    public let autoMode: ControlID?

    public init(id: ControlID, unit: UVCUnitKind, unitID: UInt8, selector: UInt8, length: Int, range: ClosedRange<Int>, seed: Int, alwaysApplied: Bool = false, autoMode: ControlID? = nil) {
        self.id = id
        self.unit = unit
        self.unitID = unitID
        self.selector = selector
        self.length = length
        self.range = range
        self.seed = seed
        self.alwaysApplied = alwaysApplied
        self.autoMode = autoMode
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

    /// What macOS calls the model of a UVC camera, in AVFoundation and in CoreMediaIO: the USB ids in
    /// decimal. The video is found by it, so that it is always the camera that gets the settings.
    public var modelID: String { "UVC Camera VendorID_\(vendorID) ProductID_\(productID)" }

    public func spec(_ id: ControlID) -> ControlSpec? {
        controls.first { $0.id == id }
    }
}

extension DeviceProfile {
    private static let cameraTerminalID: UInt8 = 1
    private static let processingUnitID: UInt8 = 3
    // Unit 4 on the Opal C1 is a vendor Extension Unit. Facet never addresses it.

    /// Opal C1, measured on hardware (see docs/uvc-control-map.md).
    /// At power-up the camera turns white balance and focus to auto, and the power line
    /// filter off, so those three are written on every apply. Order matters: an auto mode
    /// is switched off before its manual control is written.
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
            pu(.sharpness, selector: 0x08, length: 2, range: 0...4, seed: 0),        // Sharpness
            pu(.whiteBalanceAuto, selector: 0x0B, length: 1, range: 0...1, seed: 0, alwaysApplied: true), // White Balance Temperature, Auto
            pu(.whiteBalance, selector: 0x0A, length: 2, range: 2810...6500, seed: 3600, autoMode: .whiteBalanceAuto), // White Balance Temperature
            pu(.powerLine, selector: 0x05, length: 1, range: 0...2, seed: 1, alwaysApplied: true), // Power Line Frequency: `PowerLine` decides, not the seed
            ct(.focusAuto, selector: 0x08, length: 1, range: 0...1, seed: 1, alwaysApplied: true), // Focus, Auto: on by default, sharper than a fixed focus
            ct(.focus, selector: 0x06, length: 2, range: 110...255, seed: 146, autoMode: .focusAuto), // Focus Absolute; the camera reports 0 as minimum but raises anything below 110 to 110
        ]
    )

    private static func pu(_ id: ControlID, selector: UInt8, length: Int, range: ClosedRange<Int>, seed: Int, alwaysApplied: Bool = false, autoMode: ControlID? = nil) -> ControlSpec {
        ControlSpec(id: id, unit: .processingUnit, unitID: processingUnitID, selector: selector, length: length, range: range, seed: seed, alwaysApplied: alwaysApplied, autoMode: autoMode)
    }

    private static func ct(_ id: ControlID, selector: UInt8, length: Int, range: ClosedRange<Int>, seed: Int, alwaysApplied: Bool = false, autoMode: ControlID? = nil) -> ControlSpec {
        ControlSpec(id: id, unit: .cameraTerminal, unitID: cameraTerminalID, selector: selector, length: length, range: range, seed: seed, alwaysApplied: alwaysApplied, autoMode: autoMode)
    }
}
