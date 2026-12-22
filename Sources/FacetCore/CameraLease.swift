/// Shares one open camera between several users (preview, refocus): opened for the first,
/// closed after the last. An actor with synchronous closures, so opens and closes never overlap.
public actor CameraLease {
    private let open: @Sendable () throws -> Void
    private let close: @Sendable () -> Void
    private var holders = 0
    private var closedAt: ContinuousClock.Instant?

    /// `nil` while the camera is open; a day when it never was.
    public var idleTime: Duration? {
        guard holders == 0 else { return nil }
        return closedAt.map { .now - $0 } ?? .seconds(86_400)
    }

    public init(open: @escaping @Sendable () throws -> Void, close: @escaping @Sendable () -> Void) {
        self.open = open
        self.close = close
    }

    public func acquire() throws {
        if holders == 0 { try open() }
        holders += 1
    }

    public func release() {
        guard holders > 0 else { return }
        holders -= 1
        if holders == 0 { close(); closedAt = .now }
    }
}
