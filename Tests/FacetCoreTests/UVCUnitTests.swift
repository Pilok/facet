import Testing
@testable import FacetCore

@Test(arguments: [(0, false), (1, true), (2, false), (3, true), (4, false), (5, false), (255, false)] as [(UInt8, Bool)])
func onlyTheTwoStandardUnitsAreReachable(unitID: UInt8, reachable: Bool) {
    #expect(UVCUnitKind.isReachable(unitID) == reachable)
}

@Test func everyControlOfTheC1IsReachable() {
    #expect(DeviceProfile.opalC1.controls.allSatisfy { UVCUnitKind.isReachable($0.unitID) })
}
