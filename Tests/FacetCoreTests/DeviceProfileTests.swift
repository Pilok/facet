import Testing
@testable import FacetCore

@Test func opalC1ProfileNeverAddressesExtensionUnit() {
    #expect(DeviceProfile.opalC1.controls.allSatisfy { $0.unitID != 4 })
}

@Test func opalC1ProfileMatchesMeasuredMap() {
    let p = DeviceProfile.opalC1
    #expect(p.vendorID == 0x03E7)
    #expect(p.productID == 0xF63D)
    #expect(p.videoControlInterface == 1)

    // (id, unit kind, unit id, selector, length, range, seed)
    let expected: [(ControlID, UVCUnitKind, UInt8, UInt8, Int, ClosedRange<Int>, Int)] = [
        (.exposure, .processingUnit, 3, 0x01, 2, 0...18, 16),
        (.brightness, .processingUnit, 3, 0x02, 2, 0...255, 145),
        (.contrast, .processingUnit, 3, 0x03, 2, 0...100, 50),
        (.saturation, .processingUnit, 3, 0x07, 2, 0...100, 55),
        (.whiteBalance, .processingUnit, 3, 0x0A, 2, 2810...6500, 3600),
        (.sharpness, .processingUnit, 3, 0x08, 2, 0...4, 0),
        (.whiteBalanceAuto, .processingUnit, 3, 0x0B, 1, 0...1, 0),
        (.powerLine, .processingUnit, 3, 0x05, 1, 0...2, 1),
        (.focusAuto, .cameraTerminal, 1, 0x08, 1, 0...1, 1),
        (.focus, .cameraTerminal, 1, 0x06, 2, 110...255, 146),
    ]
    #expect(p.controls.count == expected.count)
    for (id, kind, unitID, selector, length, range, seed) in expected {
        let spec = try! #require(p.spec(id))
        #expect(spec.unit == kind, "\(id)")
        #expect(spec.unitID == unitID, "\(id)")
        #expect(spec.selector == selector, "\(id)")
        #expect(spec.length == length, "\(id)")
        #expect(spec.range == range, "\(id)")
        #expect(spec.seed == seed, "\(id)")
    }
}

/// Read on the C1 on 24/12/2026, the same in AVFoundation and in CoreMediaIO.
@Test func videoIsFoundByTheUSBIdentity() {
    #expect(DeviceProfile.opalC1.modelID == "UVC Camera VendorID_999 ProductID_63037")
}

@Test func unitIDMatchesUnitKind() {
    for spec in DeviceProfile.opalC1.controls {
        switch spec.unit {
        case .cameraTerminal: #expect(spec.unitID == 1)
        case .processingUnit: #expect(spec.unitID == 3)
        }
    }
}

@Test func autoModesComeBeforeTheControlsTheyLock() {
    let ids = DeviceProfile.opalC1.controls.map(\.id)
    #expect(ids.firstIndex(of: .whiteBalanceAuto)! < ids.firstIndex(of: .whiteBalance)!)
    #expect(ids.firstIndex(of: .focusAuto)! < ids.firstIndex(of: .focus)!)
    #expect(DeviceProfile.opalC1.spec(.whiteBalance)?.autoMode == .whiteBalanceAuto)
    #expect(DeviceProfile.opalC1.spec(.focus)?.autoMode == .focusAuto)
}

@Test func alwaysAppliedControlsAreTheHiddenOnes() {
    let always = Set(DeviceProfile.opalC1.controls.filter(\.alwaysApplied).map(\.id))
    #expect(always == [.powerLine, .whiteBalanceAuto, .focusAuto])
}
