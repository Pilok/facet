/// What the menu shows about the camera. Kept apart from the app so the rules are tested:
/// a late apply outcome never revives an absent camera, never ends a refocus, and never
/// erases a notice the user has not seen.
public struct StatusModel: Equatable, Sendable {
    public enum Camera: Equatable, Sendable { case notConnected, ok, mismatch, composerRunning }

    public private(set) var camera: Camera = .notConnected
    public private(set) var connected = false
    public private(set) var isRefocusing = false
    /// One-shot message (unreadable presets file, refocus result). Replaced by a newer
    /// notice or cleared by `dismissNotice`, never by an apply outcome.
    public private(set) var notice: String?

    public init() {}

    public mutating func connectionChanged(_ isConnected: Bool) {
        connected = isConnected
        if !isConnected {
            camera = .notConnected
            isRefocusing = false
        }
    }

    public mutating func applied(_ outcome: ApplyOutcome) {
        guard connected else { camera = .notConnected; return }
        switch outcome {
        case .ok: camera = .ok
        case .mismatched: camera = .mismatch
        case .disconnected: camera = .notConnected
        }
    }

    public mutating func composerBlocking() { camera = .composerRunning }

    /// Returns false when a refocus cannot start (no camera, or one already running).
    public mutating func refocusStarted() -> Bool {
        guard connected, !isRefocusing else { return false }
        isRefocusing = true
        return true
    }

    public mutating func refocusEnded() { isRefocusing = false }

    public mutating func post(_ text: String) { notice = text }
    public mutating func dismissNotice() { notice = nil }
}
