import Foundation
@testable import FacetCore

/// In-memory UVC device for tests. Thread-safe through a lock.
final class FakeDevice: UVCDevice, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [ControlID: Int] = [:]
    private var dropped: Set<ControlID>
    private let ignored: Set<ControlID>
    private let failing: Set<ControlID>
    private let disconnectAfterWrites: Int?
    /// Writes silently lost, counted from 1.
    private let dropWrites: Set<Int>
    /// Control → auto mode that makes the device refuse writes to it while non-zero.
    private let lockedWhileAuto: [ControlID: ControlID]
    private var _writes: [(spec: ControlSpec, value: Int)] = []
    private var _unanswered = 0

    init(dropWrites: Set<Int> = [], dropFirstWriteFor: Set<ControlID> = [], ignoreWritesFor: Set<ControlID> = [], failWritesFor: Set<ControlID> = [], disconnectAfterWrites: Int? = nil, initial: [ControlID: Int] = [:], lockedWhileAuto: [ControlID: ControlID] = [:]) {
        self.dropWrites = dropWrites
        self.lockedWhileAuto = lockedWhileAuto
        self.dropped = dropFirstWriteFor
        self.ignored = ignoreWritesFor
        self.failing = failWritesFor
        self.disconnectAfterWrites = disconnectAfterWrites
        self.values = initial
    }

    var writes: [(spec: ControlSpec, value: Int)] { lock.withLock { _writes } }
    /// Requests sent once the camera was gone. Each one costs a full timeout when it hangs.
    var unanswered: Int { lock.withLock { _unanswered } }
    func value(_ id: ControlID) -> Int? { lock.withLock { values[id] } }
    func writeCount(_ id: ControlID) -> Int { writes.filter { $0.spec.id == id }.count }

    private var isDisconnected: Bool {
        if let limit = disconnectAfterWrites { return _writes.count >= limit }
        return false
    }

    func read(_ spec: ControlSpec) throws -> Int {
        try lock.withLock {
            if isDisconnected { _unanswered += 1; throw UVCError.disconnected }
            return values[spec.id] ?? spec.range.lowerBound
        }
    }

    func write(_ spec: ControlSpec, value: Int) throws {
        try lock.withLock {
            if isDisconnected { _unanswered += 1; throw UVCError.disconnected }
            _writes.append((spec, value))
            if dropWrites.contains(_writes.count) { return }
            if failing.contains(spec.id) { throw UVCError.requestFailed(-536870212) }
            if let mode = lockedWhileAuto[spec.id], (values[mode] ?? 0) != 0 { throw UVCError.requestFailed(-536854449) }
            if ignored.contains(spec.id) { return }
            if dropped.contains(spec.id) { dropped.remove(spec.id); return }
            values[spec.id] = value
        }
    }
}
