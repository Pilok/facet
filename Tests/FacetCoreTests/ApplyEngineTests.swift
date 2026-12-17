import Testing
@testable import FacetCore

private let profile = DeviceProfile.opalC1
private var seedPreset: Preset { PresetLibrary.seeded(profile: profile, name: "Desk").presets[0] }

@Test func appliesAllControlsAndVerifies() {
    let device = FakeDevice()
    #expect(ApplyEngine.apply(seedPreset, profile: profile, to: device) == .ok)
    for spec in profile.controls {
        #expect(device.value(spec.id) == spec.seed, "\(spec.id)")
    }
}

@Test func clampsOutOfRangeBeforeWriting() {
    let device = FakeDevice()
    var preset = seedPreset
    preset.values[.whiteBalance] = 9000
    preset.values[.exposure] = -4
    #expect(ApplyEngine.apply(preset, profile: profile, to: device) == .ok)
    #expect(device.writes.filter { $0.spec.id == .whiteBalance }.map(\.value) == [6500])
    #expect(device.writes.filter { $0.spec.id == .exposure }.map(\.value) == [0])
}

@Test func retriesOnceOnMismatch() {
    let device = FakeDevice(dropFirstWriteFor: [.saturation])
    #expect(ApplyEngine.apply(seedPreset, profile: profile, to: device) == .ok)
    #expect(device.writeCount(.saturation) == 2)
    #expect(device.writeCount(.focus) == 1)
}

@Test func reportsPersistentMismatch() {
    let device = FakeDevice(ignoreWritesFor: [.focus])
    #expect(ApplyEngine.apply(seedPreset, profile: profile, to: device) == .mismatched([.focus]))
    #expect(device.writeCount(.focus) == 2)
}

@Test func requestFailureCountsAsMismatch() {
    let device = FakeDevice(failWritesFor: [.contrast])
    #expect(ApplyEngine.apply(seedPreset, profile: profile, to: device) == .mismatched([.contrast]))
    #expect(device.value(.focus) == 146)
}

@Test func stopsOnDisconnect() {
    let device = FakeDevice(disconnectAfterWrites: 2)
    #expect(ApplyEngine.apply(seedPreset, profile: profile, to: device) == .disconnected)
    #expect(device.writes.count == 2)
}

@Test func neverWritesUnit4() {
    let device = FakeDevice(dropFirstWriteFor: Set(ControlID.allCases))
    _ = ApplyEngine.apply(seedPreset, profile: profile, to: device)
    #expect(!device.writes.isEmpty)
    #expect(device.writes.allSatisfy { $0.spec.unitID != 4 })
}

@Test func leavesControlsAbsentFromPresetUntouched() {
    let device = FakeDevice()
    #expect(ApplyEngine.apply(Preset(name: "Focus only", values: [.focus: 80]), profile: profile, to: device) == .ok)
    #expect(Set(device.writes.map(\.spec.id)) == [.focus, .powerLine])
}

@Test func forcesPowerLineWhenPresetOmitsIt() {
    let device = FakeDevice(initial: [.powerLine: 2])
    #expect(ApplyEngine.apply(Preset(name: "No power line", values: [.focus: 80]), profile: profile, to: device) == .ok)
    #expect(device.value(.powerLine) == 1)
}

@Test func keepsPresetPowerLineWhenGiven() {
    let device = FakeDevice()
    #expect(ApplyEngine.apply(Preset(name: "60 Hz", values: [.powerLine: 2]), profile: profile, to: device) == .ok)
    #expect(device.value(.powerLine) == 2)
}

@Test func ignoresControlsMissingFromProfile() {
    let device = FakeDevice()
    #expect(ApplyEngine.apply(Preset(name: "Sharp", values: [.sharpness: 3, .focus: 80]), profile: profile, to: device) == .ok)
    #expect(!device.writes.contains { $0.spec.id == .sharpness })
}
