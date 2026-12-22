import Foundation
import Testing
@testable import FacetCore

private final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var _events: [String] = []
    var events: [String] { lock.withLock { _events } }
    func add(_ event: String) { lock.withLock { _events.append(event) } }
}

private struct Refused: Error {}

@Test func leaseOpensOnceForTwoHoldersAndClosesAfterTheLast() async throws {
    let log = Log()
    let lease = CameraLease(open: { log.add("open") }, close: { log.add("close") })
    try await lease.acquire()
    try await lease.acquire()
    await lease.release()
    #expect(log.events == ["open"])
    await lease.release()
    #expect(log.events == ["open", "close"])
}

@Test func leaseReopensAfterClosing() async throws {
    let log = Log()
    let lease = CameraLease(open: { log.add("open") }, close: { log.add("close") })
    try await lease.acquire()
    await lease.release()
    try await lease.acquire()
    #expect(log.events == ["open", "close", "open"])
}

@Test func leaseFailedOpenHoldsNothing() async {
    let log = Log()
    let lease = CameraLease(open: { throw Refused() }, close: { log.add("close") })
    await #expect(throws: Refused.self) { try await lease.acquire() }
    await lease.release()
    #expect(log.events.isEmpty)
}
