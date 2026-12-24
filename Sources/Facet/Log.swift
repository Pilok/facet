import os

/// Numbers and states only: no image, no preset name.
/// Read with: /usr/bin/log show --last 1h --predicate 'subsystem == "io.github.pilok.facet"'
extension Logger {
    private static let facet = "io.github.pilok.facet"
    /// Plug, unplug, writes of a preset, video.
    static let camera = Logger(subsystem: facet, category: "camera")
    /// Measures and corrections of the auto mode.
    static let auto = Logger(subsystem: facet, category: "auto")
}
