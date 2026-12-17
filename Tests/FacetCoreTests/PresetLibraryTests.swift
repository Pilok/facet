import Testing
@testable import FacetCore

private func library(_ names: [String], lastUsed: String? = nil) -> PresetLibrary {
    var lib = PresetLibrary.seeded(profile: .opalC1, name: names[0])
    for n in names.dropFirst() { try! lib.add(Preset(name: n, values: [.focus: 100])) }
    if let lastUsed { try! lib.markUsed(lastUsed) }
    return lib
}

@Test func seededLibraryHasOnePresetWithProfileSeeds() {
    let lib = PresetLibrary.seeded(profile: .opalC1, name: "Desk")
    #expect(lib.version == 1)
    #expect(lib.presets.count == 1)
    #expect(lib.lastUsed == "Desk")
    let p = lib.presets[0]
    #expect(p.name == "Desk")
    for spec in DeviceProfile.opalC1.controls {
        #expect(p.values[spec.id] == spec.seed, "\(spec.id)")
    }
    #expect(p.values.count == DeviceProfile.opalC1.controls.count)
}

@Test func renameRefusesEmptyAndDuplicate() {
    var lib = library(["Desk", "Evening"])
    #expect(throws: PresetError.emptyName) { try lib.rename("Desk", to: "") }
    #expect(throws: PresetError.emptyName) { try lib.rename("Desk", to: "   ") }
    #expect(throws: PresetError.duplicateName) { try lib.rename("Desk", to: "Evening") }
    #expect(throws: PresetError.notFound) { try lib.rename("Nope", to: "Other") }
    #expect(lib.presets.map(\.name) == ["Desk", "Evening"])
}

@Test func renameMovesLastUsed() throws {
    var lib = library(["Desk", "Evening"], lastUsed: "Evening")
    try lib.rename("Evening", to: "Lamp")
    #expect(lib.lastUsed == "Lamp")
    #expect(lib.preset(named: "Lamp") != nil)
}

@Test func addRefusesEmptyAndDuplicate() {
    var lib = library(["Desk"])
    #expect(throws: PresetError.emptyName) { try lib.add(Preset(name: " ", values: [:])) }
    #expect(throws: PresetError.duplicateName) { try lib.add(Preset(name: "Desk", values: [:])) }
}

@Test func deleteRefusesLastPreset() {
    var lib = library(["Desk"])
    #expect(throws: PresetError.lastPreset) { try lib.delete("Desk") }
    #expect(lib.presets.count == 1)
}

@Test func deletingLastUsedMovesLastUsedToFirstRemaining() throws {
    var lib = library(["Desk", "Evening", "Backlight"], lastUsed: "Desk")
    try lib.delete("Desk")
    #expect(lib.lastUsed == "Evening")
    #expect(lib.presets.map(\.name) == ["Evening", "Backlight"])
}

@Test func updateReplacesValuesOfNamedPreset() throws {
    var lib = library(["Desk"])
    try lib.update(Preset(name: "Desk", values: [.focus: 10]))
    #expect(lib.preset(named: "Desk")?.values == [.focus: 10])
    #expect(throws: PresetError.notFound) { try lib.update(Preset(name: "Nope", values: [:])) }
}

@Test func markUsedRefusesUnknownPreset() {
    var lib = library(["Desk"])
    #expect(throws: PresetError.notFound) { try lib.markUsed("Nope") }
}
