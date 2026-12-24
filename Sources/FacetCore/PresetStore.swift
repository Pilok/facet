import Foundation

public enum PresetStoreError: Error, Equatable {
    /// The file on disk could not be used nor moved aside: writing would destroy it.
    case blocked
}

/// Reads and writes the preset library as JSON. A damaged file is moved aside as
/// `presets.json.bad-<timestamp>` and replaced by a freshly seeded library. When that is not
/// possible, or when the file cannot even be read, nothing is written until the next `load`.
public struct PresetStore: Sendable {
    public enum Source: Equatable, Sendable {
        case file
        /// No file yet, as on first launch.
        case absent
        /// The file was damaged, and is kept there.
        case recovered(URL)
        /// The file is still in place, and `save` refuses to replace it.
        case blocked
    }

    public let fileURL: URL
    public let profile: DeviceProfile
    public let seedName: String
    private var isBlocked = false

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

    /// The library to use, seeded when it does not come from the file.
    public mutating func load() -> (library: PresetLibrary, source: Source) {
        isBlocked = false
        let seeded = PresetLibrary.seeded(profile: profile, name: seedName)
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return (seeded, .absent)
        } catch {
            // Not moved aside, although a rename would work: the presets in it may be fine.
            isBlocked = true
            return (seeded, .blocked)
        }
        if var library = Self.decode(data) {
            library.normalize()
            return (library, .file)
        }
        if let backup = backUpDamagedFile() { return (seeded, .recovered(backup)) }
        isBlocked = true
        return (seeded, .blocked)
    }

    /// Stays refused once blocked, even if the file is repaired meanwhile: `library` does not come from it.
    public func save(_ library: PresetLibrary) throws {
        guard !isBlocked else { throw PresetStoreError.blocked }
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

    private func backUpDamagedFile() -> URL? {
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
