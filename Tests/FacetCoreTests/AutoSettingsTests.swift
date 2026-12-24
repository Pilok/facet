import Foundation
import Testing
@testable import FacetCore

private let day = Preset(name: "Day", values: [.exposure: 10, .brightness: 110])
private func library() -> PresetLibrary {
    PresetLibrary(presets: [day, Preset(name: "Night", values: [.exposure: 8])], lastUsed: "Day")
}

/// A file written before auto mode existed must load as is: a refused file is set aside.
@Test func presetsWithoutAutoStillLoad() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("presets.json")
    try Data(#"{"lastUsed":"Day","presets":[{"name":"Day","values":{"exposure":10}}],"version":1}"#.utf8).write(to: url)
    var store = PresetStore(fileURL: url, profile: .opalC1, seedName: "Desk")
    let (loaded, source) = store.load()
    #expect(source == .file)
    #expect(loaded.presets.map(\.name) == ["Day"])
    #expect(loaded.auto == nil)
    #expect(!loaded.autoSelected)
}

@Test func autoTargetSurvivesSaving() throws {
    var library = library()
    library.setAutoTarget(Look(luma: 121, warmth: 0.07), base: day)
    try library.selectAuto()
    let copy = try JSONDecoder().decode(PresetLibrary.self, from: JSONEncoder().encode(library))
    #expect(copy == library)
    #expect(copy.version == 1)
    #expect(copy.autoSelected)
}

@Test func autoNeedsATarget() {
    var library = library()
    #expect(throws: PresetError.notFound) { try library.selectAuto() }
}

@Test func choosingAPresetLeavesAutoAndKeepsItsTarget() throws {
    var library = library()
    library.setAutoTarget(Look(luma: 121, warmth: 0.07), base: day)
    try library.selectAuto()
    try library.markUsed("Night")
    #expect(!library.autoSelected)
    #expect(library.auto?.target.luma == 121)
}

/// The target keeps its own copy of the settings it was measured with.
@Test func editingAPresetLeavesTheAutoBaseAlone() throws {
    var library = library()
    library.setAutoTarget(Look(luma: 121, warmth: 0.07), base: day)
    try library.update(Preset(name: "Day", values: [.exposure: 7]))
    #expect(library.auto?.base.values[.exposure] == 10)
}

@Test func lookOfAnEvenPatch() {
    var meter = LookMeter()
    #expect(meter.look == nil)
    for _ in 0..<10 { meter.add(y: 120, cb: 128, cr: 128) }
    #expect(abs(meter.look!.luma - 120) < 0.01)
    #expect(abs(meter.look!.warmth) < 0.001)
}

/// Same formula as the measurements the correction constants come from: BT.709, full range.
@Test func warmthIsRedOverBlue() {
    var meter = LookMeter()
    meter.add(y: 100, cb: 108, cr: 148)
    let expected = log2((100 + 1.5748 * 20) / (100 - 1.8556 * 20))
    #expect(abs(meter.look!.warmth - expected) < 0.001)
}

/// Vision counts from the bottom, pixels from the top; the edges of the face box are hair and background.
@Test func measuredAreaIsTheMiddleOfTheFace() {
    let area = LookMeter.area(ofFace: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.4))
    #expect(abs(area.minX - 0.44) < 0.001 && abs(area.width - 0.12) < 0.001)
    #expect(abs(area.minY - 0.18) < 0.001 && abs(area.height - 0.24) < 0.001)
}

@Test func medianLookIgnoresAStrayMeasure() {
    let looks = [120, 122, 240, 121, 119].map { Look(luma: $0, warmth: $0 / 1000) }
    #expect(Look.median(of: looks) == Look(luma: 121, warmth: 0.121))
    #expect(Look.median(of: []) == nil)
}

/// A damaged auto target must not cost the user the presets.
@Test func aDamagedAutoTargetIsDroppedAlone() throws {
    let json = #"{"lastUsed":"Day","presets":[{"name":"Day","values":{"exposure":10}}],"version":1,"auto":{"target":{"luma":1}}}"#
    let library = try JSONDecoder().decode(PresetLibrary.self, from: Data(json.utf8))
    #expect(library.presets.map(\.name) == ["Day"])
    #expect(library.auto == nil)
}
