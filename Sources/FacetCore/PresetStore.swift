import Foundation

/// Reads and writes the preset library as JSON. A file that cannot be used is moved
/// aside as `presets.json.bad-<timestamp>` and replaced by a freshly seeded library.
public struct PresetStore: Sendable {
    public let fileURL: URL
    public let profile: DeviceProfile
    public let seedName: String

    public init(fileURL: URL, profile: DeviceProfile, seedName: String) {
        self.fileURL = fileURL
        self.profile = profile
        self.seedName = seedName
    }

    /// Default location: `~/Library/Application Support/Facet/presets.json`.
    public static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Facet", isDirectory: true).appendingPathComponent("presets.json")
    }

    public func load() -> (library: PresetLibrary, recoveredFrom: URL?) {
        let seeded = PresetLibrary.seeded(profile: profile, name: seedName)
        guard let data = try? Data(contentsOf: fileURL) else {
            return (seeded, nil)
        }
        if var library = Self.decode(data) {
            library.normalize()
            return (library, nil)
        }
        return (seeded, backUpUnreadableFile())
    }

    public func save(_ library: PresetLibrary) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(library)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private struct VersionProbe: Decodable { let version: Int }

    private static func decode(_ data: Data) -> PresetLibrary? {
        let decoder = JSONDecoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data),
              probe.version == PresetLibrary.currentVersion,
              let library = try? decoder.decode(PresetLibrary.self, from: data),
              !library.presets.isEmpty
        else { return nil }
        return library
    }

    private func backUpUnreadableFile() -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let dir = fileURL.deletingLastPathComponent()
        var backup = dir.appendingPathComponent("\(fileURL.lastPathComponent).bad-\(stamp)")
        var n = 2
        while FileManager.default.fileExists(atPath: backup.path) {
            backup = dir.appendingPathComponent("\(fileURL.lastPathComponent).bad-\(stamp)-\(n)")
            n += 1
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: backup)
            return backup
        } catch {
            return nil
        }
    }
}
