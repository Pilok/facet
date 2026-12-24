import Foundation
import Testing
@testable import FacetCore

private func tempDir() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("facet-tests-\(UUID().uuidString)")
    return url
}

private func store(in dir: URL) -> PresetStore {
    PresetStore(fileURL: dir.appendingPathComponent("presets.json"), profile: .opalC1, seedName: "Desk")
}

private func backups(in dir: URL) -> [URL] {
    let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return items.filter { $0.lastPathComponent.hasPrefix("presets.json.bad-") }
}

@Test func saveThenLoadRoundTrips() throws {
    let dir = tempDir()
    var s = store(in: dir)
    var lib = PresetLibrary.seeded(profile: .opalC1, name: "Desk")
    try lib.add(Preset(name: "Evening", values: [.exposure: 12, .focus: 90]))
    try lib.markUsed("Evening")
    try s.save(lib)
    let (loaded, source) = s.load()
    #expect(source == .file)
    #expect(loaded == lib)
}

@Test func savedFileUsesStringKeys() throws {
    let dir = tempDir()
    let s = store(in: dir)
    try s.save(PresetLibrary.seeded(profile: .opalC1, name: "Desk"))
    let text = try String(contentsOf: dir.appendingPathComponent("presets.json"), encoding: .utf8)
    #expect(text.contains("\"whiteBalance\" : 3600"))
}

@Test func missingFileSeeds() throws {
    let dir = tempDir()
    var s = store(in: dir)
    let (lib, source) = s.load()
    #expect(source == .absent)
    #expect(lib == PresetLibrary.seeded(profile: .opalC1, name: "Desk"))
    // Nor its folder, on a Mac that never had Facet: the first save makes both.
    #expect(!FileManager.default.fileExists(atPath: s.fileURL.deletingLastPathComponent().path))
    try s.save(lib)
    #expect(s.load() == (lib, .file))
}

@Test(arguments: ["{not json", "", "{\"version\": 99, \"presets\": [], \"lastUsed\": \"x\"}", "{\"version\": 1, \"presets\": [], \"lastUsed\": \"x\"}"])
func unreadableFileIsBackedUpAndReseeded(contents: String) throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("presets.json")
    try Data(contents.utf8).write(to: file)

    var s = store(in: dir)
    let (lib, source) = s.load()

    guard case .recovered(let backup) = source else { Issue.record("\(source)"); return }
    #expect(backup.lastPathComponent.hasPrefix("presets.json.bad-"))
    #expect(try Data(contentsOf: backup) == Data(contents.utf8))
    #expect(lib == PresetLibrary.seeded(profile: .opalC1, name: "Desk"))
    #expect(backups(in: dir).count == 1)
    try s.save(lib)
}

// MARK: A file that must not be touched

private let presets = Data("""
    {"version": 1, "lastUsed": "Mine", "presets": [{"name": "Mine", "values": {"focus": 150}}]}
    """.utf8)

/// Facet could move it aside, but the file may be fine: only its permissions are wrong.
@Test func aFileThatCannotBeReadIsLeftWhereItIs() throws {
    let dir = tempDir(), file = dir.appendingPathComponent("presets.json")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try presets.write(to: file)
    chmod(file.path, 0o000)
    var s = store(in: dir)
    let (lib, source) = s.load()
    #expect(source == .blocked)
    #expect(lib == PresetLibrary.seeded(profile: .opalC1, name: "Desk"))
    #expect(throws: PresetStoreError.blocked) { try s.save(lib) }

    // Repaired while Facet runs: it still holds presets of its own, which must not replace these.
    chmod(file.path, 0o600)
    #expect(throws: PresetStoreError.blocked) { try s.save(lib) }
    #expect(try Data(contentsOf: file) == presets)
    #expect(backups(in: dir).isEmpty)

    // Opened again.
    #expect(s.load().source == .file)
    try s.save(lib)
}

@Test func aDamagedFileThatCannotBeMovedAsideIsLeftAsItIs() throws {
    let dir = tempDir(), file = dir.appendingPathComponent("presets.json"), damaged = Data("{not json".utf8)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try damaged.write(to: file)
    chmod(dir.path, 0o500)
    var s = store(in: dir)
    let (lib, source) = s.load()
    chmod(dir.path, 0o700)
    #expect(source == .blocked)
    #expect(throws: PresetStoreError.blocked) { try s.save(lib) }
    #expect(try Data(contentsOf: file) == damaged)
    #expect(backups(in: dir).isEmpty)
}

@Test func corruptFileIsBackedUpAndReseeded() throws {
    try unreadableFileIsBackedUpAndReseeded(contents: "{not json")
}

@Test func futureVersionIsBackedUpAndReseeded() throws {
    try unreadableFileIsBackedUpAndReseeded(contents: "{\"version\": 99, \"presets\": [], \"lastUsed\": \"x\"}")
}

@Test func lastUsedPointingToMissingPresetFallsBackToFirst() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let json = """
    {"version": 1, "lastUsed": "Gone", "presets": [{"name": "A", "values": {"focus": 10}}, {"name": "B", "values": {}}]}
    """
    try Data(json.utf8).write(to: dir.appendingPathComponent("presets.json"))
    var s = store(in: dir)
    let (lib, source) = s.load()
    #expect(source == .file)
    #expect(lib.lastUsed == "A")
    #expect(lib.preset(named: "A")?.values == [.focus: 10])
}

@Test func unknownControlKeysAreIgnored() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let json = """
    {"version": 1, "lastUsed": "A", "presets": [{"name": "A", "values": {"focus": 10, "zoom": 3}}]}
    """
    try Data(json.utf8).write(to: dir.appendingPathComponent("presets.json"))
    var s = store(in: dir)
    let (lib, source) = s.load()
    #expect(source == .file)
    #expect(lib.preset(named: "A")?.values == [.focus: 10])
}

/// Edited by hand: every lookup goes by name, so the second "Day" could be neither chosen nor changed.
@Test func presetsOfTheSameNameAreNumbered() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let json = """
    {"version": 1, "lastUsed": "Day", "presets": [
        {"name": "Day", "values": {"focus": 111}}, {"name": "Day", "values": {"focus": 112}}, {"name": "Night", "values": {}},
        {"name": "Day", "values": {"focus": 113}}, {"name": "Day 2", "values": {"focus": 114}}]}
    """
    try Data(json.utf8).write(to: dir.appendingPathComponent("presets.json"))
    var s = store(in: dir)
    let (lib, source) = s.load()
    #expect(source == .file)
    #expect(lib.presets.map(\.name) == ["Day", "Day 3", "Night", "Day 4", "Day 2"])
    #expect(lib.presets.map { $0.values[.focus] } == [111, 112, nil, 113, 114])
    #expect(lib.lastUsed == "Day")

    try s.save(lib)
    #expect(s.load().library == lib)
}
