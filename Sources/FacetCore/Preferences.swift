import Foundation

/// Frequency of the mains, for the filter that keeps artificial light from flickering in the image.
/// It depends on where the Mac is, so it is not a part of the presets.
public enum PowerLine: Int, CaseIterable, Sendable {
    /// The raw values are the camera's (UVC Power Line Frequency, where 0 turns the filter off).
    case hz50 = 1, hz60 = 2

    /// Regions with 60 Hz everywhere, in ISO 3166 codes, from the IEC data gathered in
    /// https://en.wikipedia.org/wiki/Mains_electricity_by_country (read on 24/12/2026).
    /// Those with both, Japan among them, start at 50 Hz like the rest of the world.
    private static let regionsAt60: Set<String> = [
        "AG", "AI", "AS", "AW", "BL", "BM", "BR", "BS", "BZ", "CA", "CO", "CR", "CU", "DO", "EC", "FM", "GT", "GU", "HN", "HT", "KN", "KP", "KR",
        "KY", "MF", "MH", "MS", "MX", "NI", "PA", "PE", "PH", "PR", "PW", "SA", "SR", "SV", "SX", "TC", "TT", "TW", "US", "VE", "VG", "VI",
    ]

    public static func usual(in region: String?) -> PowerLine {
        region.map(regionsAt60.contains) == true ? .hz60 : .hz50
    }
}

/// What Facet remembers about this Mac, apart from the presets.
public struct Preferences: @unchecked Sendable {  // `UserDefaults` is thread-safe.
    private static let powerLineKey = "powerLine", hasSeenCameraKey = "hasSeenCamera"
    private let defaults: UserDefaults
    private let region: String?

    public init(defaults: UserDefaults = .standard, region: String? = Locale.current.region?.identifier) {
        self.defaults = defaults
        self.region = region
    }

    /// The region decides until the user does.
    public var powerLine: PowerLine {
        get { PowerLine(rawValue: defaults.integer(forKey: Self.powerLineKey)) ?? .usual(in: region) }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.powerLineKey) }
    }

    /// Whether a C1 was ever plugged into this Mac while Facet was running.
    public var hasSeenCamera: Bool {
        get { defaults.bool(forKey: Self.hasSeenCameraKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.hasSeenCameraKey) }
    }
}
