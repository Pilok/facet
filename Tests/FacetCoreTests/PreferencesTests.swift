import Foundation
import Testing
@testable import FacetCore

/// In memory: a suite would leave an empty file in ~/Library/Preferences.
private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}

@Test(arguments: [("BE", .hz50), ("FR", .hz50), ("GB", .hz50), ("AU", .hz50), ("US", .hz60), ("CA", .hz60), ("BR", .hz60), ("KR", .hz60),
                  // Both frequencies, depending on the place.
                  ("JP", .hz50), ("GY", .hz50), ("001", .hz50), (nil, .hz50)] as [(String?, PowerLine)])
func theFlickerFilterStartsFromTheRegion(region: String?, expected: PowerLine) {
    #expect(PowerLine.usual(in: region) == expected)
    #expect(Preferences(defaults: MemoryDefaults(), region: region).powerLine == expected)
}

@Test func theChosenFrequencyWinsOverTheRegion() {
    let defaults = MemoryDefaults(), preferences = Preferences(defaults: defaults, region: "BE")
    preferences.powerLine = .hz60
    #expect(preferences.powerLine == .hz60)
    #expect(Preferences(defaults: defaults, region: "BE").powerLine == .hz60)
    preferences.powerLine = .hz50
    #expect(preferences.powerLine == .hz50)
}

@Test func aCameraSeenOnceIsRemembered() {
    let defaults = MemoryDefaults(), preferences = Preferences(defaults: defaults, region: nil)
    #expect(!preferences.hasSeenCamera)
    preferences.hasSeenCamera = true
    #expect(Preferences(defaults: defaults, region: nil).hasSeenCamera)
}

/// The filter's values in the camera: 0 would turn it off.
@Test func frequenciesHaveTheValuesOfTheCamera() {
    #expect(PowerLine.hz50.rawValue == 1 && PowerLine.hz60.rawValue == 2)
    #expect(PowerLine.allCases.allSatisfy { DeviceProfile.opalC1.spec(.powerLine)!.range.contains($0.rawValue) })
}
