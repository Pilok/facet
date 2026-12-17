import Testing
@testable import FacetCore

@Test func evRoundTrip() {
    #expect(Conversions.ev(fromExposure: 11) == -2)
    #expect(Conversions.ev(fromExposure: 13) == -4)
    #expect(Conversions.ev(fromExposure: 16) == -7)
    #expect(Conversions.exposure(fromEV: -7) == 16)
}

@Test func saturationOffsetRoundTrip() {
    #expect(Conversions.offset(fromRaw: 55) == 5)
    #expect(Conversions.raw(fromOffset: -50) == 0)
}

@Test func clampsToRange() {
    let wb = DeviceProfile.opalC1.spec(.whiteBalance)!
    let contrast = DeviceProfile.opalC1.spec(.contrast)!
    #expect(Conversions.clamp(9000, to: wb) == 6500)
    #expect(Conversions.clamp(-3, to: contrast) == 0)
}
