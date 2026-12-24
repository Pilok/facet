import Foundation

/// A named set of raw UVC values. Controls absent from `values` are left untouched on apply.
public struct Preset: Codable, Equatable, Sendable {
    public var name: String
    public var values: [ControlID: Int]

    public init(name: String, values: [ControlID: Int]) {
        self.name = name
        self.values = values
    }

    private enum CodingKeys: String, CodingKey { case name, values }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        // Keys are control names. Unknown keys (from a newer version) are ignored.
        let raw = try c.decode([String: Int].self, forKey: .values)
        values = Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in
            ControlID(rawValue: key).map { ($0, value) }
        })
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }), forKey: .values)
    }
}

public enum PresetError: Error, Equatable {
    case emptyName, duplicateName, notFound, lastPreset
}

/// Auto mode: the look to hold, and the settings it was measured with.
public struct AutoSettings: Codable, Equatable, Sendable {
    public var target: Look
    /// A copy, so that editing or deleting the preset it came from changes nothing here.
    public var base: Preset
    public var selected: Bool
}

/// All presets plus the one applied at the next plug-in.
public struct PresetLibrary: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var presets: [Preset]
    public var lastUsed: String
    /// Optional, so files written before auto mode still load under the same version.
    public private(set) var auto: AutoSettings?

    public var autoSelected: Bool { auto?.selected ?? false }

    public init(version: Int = PresetLibrary.currentVersion, presets: [Preset], lastUsed: String) {
        self.version = version
        self.presets = presets
        self.lastUsed = lastUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        presets = try c.decode([Preset].self, forKey: .presets)
        lastUsed = try c.decode(String.self, forKey: .lastUsed)
        // A damaged target is dropped alone: it must not cost the user the presets.
        auto = (try? c.decodeIfPresent(AutoSettings.self, forKey: .auto)) ?? nil
    }

    /// A library holding one preset made of the profile's seed values.
    public static func seeded(profile: DeviceProfile, name: String) -> PresetLibrary {
        let values = Dictionary(uniqueKeysWithValues: profile.controls.map { ($0.id, $0.seed) })
        return PresetLibrary(presets: [Preset(name: name, values: values)], lastUsed: name)
    }

    public func preset(named name: String) -> Preset? {
        presets.first { $0.name == name }
    }

    public mutating func add(_ preset: Preset) throws {
        var preset = preset
        preset.name = try validNewName(preset.name)
        presets.append(preset)
    }

    public mutating func rename(_ old: String, to new: String) throws {
        guard let i = index(of: old) else { throw PresetError.notFound }
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == old { return }
        let name = try validNewName(new)
        presets[i].name = name
        if lastUsed == old { lastUsed = name }
    }

    public mutating func delete(_ name: String) throws {
        guard let i = index(of: name) else { throw PresetError.notFound }
        guard presets.count > 1 else { throw PresetError.lastPreset }
        presets.remove(at: i)
        if lastUsed == name { lastUsed = presets[0].name }
    }

    public mutating func update(_ preset: Preset) throws {
        guard let i = index(of: preset.name) else { throw PresetError.notFound }
        presets[i] = preset
    }

    public mutating func markUsed(_ name: String) throws {
        guard index(of: name) != nil else { throw PresetError.notFound }
        lastUsed = name
        auto?.selected = false
    }

    /// Keeps the current choice of mode.
    public mutating func setAutoTarget(_ target: Look, base: Preset) {
        auto = AutoSettings(target: target, base: base, selected: autoSelected)
    }

    public mutating func selectAuto() throws {
        guard auto != nil else { throw PresetError.notFound }
        auto?.selected = true
    }

    /// Repairs a decoded library, as after an edit by hand: a name used twice gets a number, and
    /// `lastUsed` names a preset. Written at the next save.
    mutating func normalize() {
        var taken = Set(presets.map(\.name)), seen: Set<String> = []
        for i in presets.indices where !seen.insert(presets[i].name).inserted {
            var number = 2
            while taken.contains("\(presets[i].name) \(number)") { number += 1 }
            presets[i].name += " \(number)"
            taken.insert(presets[i].name)
        }
        if preset(named: lastUsed) == nil, let first = presets.first { lastUsed = first.name }
    }

    private func index(of name: String) -> Int? {
        presets.firstIndex { $0.name == name }
    }

    private func validNewName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PresetError.emptyName }
        guard index(of: trimmed) == nil else { throw PresetError.duplicateName }
        return trimmed
    }
}
