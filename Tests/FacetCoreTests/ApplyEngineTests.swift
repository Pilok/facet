import Testing
@testable import FacetCore

private let profile = DeviceProfile.opalC1
/// The seed with autofocus off, so that every control of the profile is written.
private var seedPreset: Preset {
    var preset = PresetLibrary.seeded(profile: profile, name: "Desk").presets[0]
    preset.values[.focusAuto] = 0
    return preset
}

@Test func appliesAllControlsAndVerifies() {
    let device = FakeDevice()
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .ok)
    for spec in profile.controls {
        #expect(device.value(spec.id) == (spec.id == .focusAuto ? 0 : spec.seed), "\(spec.id)")
    }
}

@Test func clampsOutOfRangeBeforeWriting() {
    let device = FakeDevice()
    var preset = seedPreset
    preset.values[.whiteBalance] = 9000
    preset.values[.exposure] = -4
    #expect(ApplyEngine.apply(preset, powerLine: .hz50, profile: profile, to: device) == .ok)
    #expect(device.writes.filter { $0.spec.id == .whiteBalance }.map(\.value) == [6500])
    #expect(device.writes.filter { $0.spec.id == .exposure }.map(\.value) == [0])
}

@Test func retriesOnceOnMismatch() {
    let device = FakeDevice(dropFirstWriteFor: [.saturation])
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .ok)
    #expect(device.writeCount(.saturation) == 2)
    #expect(device.writeCount(.focus) == 1)
}

@Test func reportsPersistentMismatch() {
    let device = FakeDevice(ignoreWritesFor: [.focus])
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .mismatched([.focus]))
    #expect(device.writeCount(.focus) == 2)
}

@Test func requestFailureCountsAsMismatch() {
    let device = FakeDevice(failWritesFor: [.contrast])
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .mismatched([.contrast]))
    #expect(device.value(.focus) == 146)
}

@Test func stopsOnDisconnect() {
    let device = FakeDevice(disconnectAfterWrites: 2)
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .disconnected)
    #expect(device.writes.count == 2)
}

/// A camera that hangs answers each request with a timeout of a second: one is enough.
@Test(arguments: [0, 1, 5])
func stopsAtTheFirstRequestWithoutAnAnswer(writes: Int) {
    let device = FakeDevice(disconnectAfterWrites: writes)
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .disconnected)
    #expect(device.unanswered == 1)
}

@Test func neverWritesUnit4() {
    let device = FakeDevice(dropFirstWriteFor: Set(ControlID.allCases))
    _ = ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device)
    #expect(!device.writes.isEmpty)
    #expect(device.writes.allSatisfy { $0.spec.unitID != 4 })
}

@Test func leavesControlsAbsentFromPresetUntouched() {
    let device = FakeDevice()
    #expect(ApplyEngine.apply(Preset(name: "Focus only", values: [.focus: 120, .focusAuto: 0]), powerLine: .hz50, profile: profile, to: device) == .ok)
    #expect(Set(device.writes.map(\.spec.id)) == [.focus, .focusAuto, .whiteBalanceAuto, .powerLine])
}

/// Presets hold a value, from the time when it was theirs: it no longer counts.
@Test(arguments: [nil, 0, 1, 2] as [Int?], PowerLine.allCases)
func powerLineFollowsTheMacAndNotThePreset(inPreset: Int?, mains: PowerLine) {
    let device = FakeDevice()
    var preset = Preset(name: "Any", values: [.focus: 120])
    preset.values[.powerLine] = inPreset
    #expect(ApplyEngine.apply(preset, powerLine: mains, profile: profile, to: device) == .ok)
    #expect(device.writes.filter { $0.spec.id == .powerLine }.map(\.value) == [mains.rawValue])
}

@Test func ignoresControlsMissingFromProfile() {
    let small = DeviceProfile(name: "Focus only", vendorID: 1, productID: 1, videoControlInterface: 1, controls: [profile.spec(.focus)!])
    let device = FakeDevice()
    #expect(ApplyEngine.apply(Preset(name: "Sharp", values: [.sharpness: 3, .focus: 80]), powerLine: .hz50, profile: small, to: device) == .ok)
    #expect(device.writes.map(\.spec.id) == [.focus])
}

@Test func switchesAutoModesOffBeforeManualWrites() {
    // On the C1 both auto modes are on at power-up and lock the manual controls.
    let device = FakeDevice(initial: [.whiteBalanceAuto: 1, .focusAuto: 1], lockedWhileAuto: [.whiteBalance: .whiteBalanceAuto, .focus: .focusAuto])
    #expect(ApplyEngine.apply(seedPreset, powerLine: .hz50, profile: profile, to: device) == .ok)
    #expect(device.value(.whiteBalance) == 3600)
    #expect(device.value(.focus) == 146)
    #expect(device.value(.focusAuto) == 0)
}

@Test func skipsManualControlWhenPresetKeepsAutoOn() {
    var preset = seedPreset
    preset.values[.focusAuto] = 1
    let device = FakeDevice(initial: [.focusAuto: 1], lockedWhileAuto: [.focus: .focusAuto])
    #expect(ApplyEngine.apply(preset, powerLine: .hz50, profile: profile, to: device) == .ok)
    #expect(device.writeCount(.focus) == 0)
    #expect(device.value(.focusAuto) == 1)
}

@Test func seededPresetLeavesFocusToTheCamera() {
    let preset = PresetLibrary.seeded(profile: .opalC1, name: "Desk").presets[0]
    let device = FakeDevice(initial: [.focusAuto: 0, .focus: 146], lockedWhileAuto: [.focus: .focusAuto])
    #expect(ApplyEngine.apply(preset, powerLine: .hz50, profile: .opalC1, to: device) == .ok)
    #expect(device.value(.focusAuto) == 1)
    #expect(device.writeCount(.focus) == 0)
}
