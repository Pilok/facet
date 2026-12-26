/// Serializes everything that touches the camera and coalesces bursts of applies.
///
/// - An arrival request waits `settle`; only the latest request of a burst applies.
/// - A request with `settle: .zero` (preset change) applies at once and supersedes
///   any arrival still waiting.
/// - The preset is built by `make` when the apply runs, so the latest choice wins.
/// - `exclusive` runs other camera work (slider writes, refocus) in the same queue:
///   nothing ever overlaps an apply.
public actor ApplyScheduler {
    private let settle: Duration
    private let apply: @Sendable (Preset) async -> ApplyOutcome
    private var generation = 0
    private var tail: Task<Void, Never>?
    private var bootingUntil: ContinuousClock.Instant?
    /// Settings with a `latest` write waiting for its turn.
    private var waiting: Set<ControlID> = []

    public init(settle: Duration, apply: @escaping @Sendable (Preset) async -> ApplyOutcome) {
        self.settle = settle
        self.apply = apply
    }

    /// Returns the outcome, or `nil` when a newer request superseded this one.
    public func request(_ make: @escaping @Sendable () async -> Preset, settle: Duration? = nil) async -> ApplyOutcome? {
        await run(make, after: settle ?? self.settle, as: nextGeneration())
    }

    private func run(_ make: @escaping @Sendable () async -> Preset, after wait: Duration, as mine: Int) async -> ApplyOutcome? {
        if wait > .zero { try? await Task.sleep(for: wait) }
        guard isLatest(mine) else { return nil }
        return await enqueueApply(make).value
    }

    private func enqueueApply(_ make: @escaping @Sendable () async -> Preset) -> Task<ApplyOutcome, Never> {
        let previous = tail
        let apply = self.apply
        let task = Task {
            await previous?.value
            return await apply(await make())
        }
        tail = Task { _ = await task.value }
        return task
    }

    /// Applies after a plug-in, then once more `confirmAfter` later: the C1 accepts writes
    /// while it is still booting, then puts its image controls back to factory values.
    /// Both applies are one request: any newer one, even during the first apply, cancels what is left.
    public func arrival(_ make: @escaping @Sendable () async -> Preset, confirmAfter: Duration, report: @Sendable (ApplyOutcome) async -> Void) async {
        bootingUntil = .now + settle + confirmAfter
        let mine = nextGeneration()
        guard let first = await run(make, after: settle, as: mine) else { return }
        await report(first)
        guard let second = await run(make, after: confirmAfter, as: mine) else { return }
        await report(second)
    }

    /// Applies the user's choice at once, then runs `followUp` in the queue unless a newer
    /// request arrived. While the camera may still be booting, the choice is applied once more
    /// `confirmAfter` later, for the same reason as in `arrival`.
    public func change(_ make: @escaping @Sendable () async -> Preset, confirmAfter: Duration, report: @Sendable (ApplyOutcome) async -> Void, followUp: @escaping @Sendable () async -> Void) async {
        let booting = bootingUntil.map { ContinuousClock.now < $0 } ?? false
        let mine = nextGeneration()
        // Queued together: nothing, not even the wait before quitting, comes in between.
        let applying = enqueueApply(make)
        let following = enqueue {
            guard await applying.value != .disconnected, await self.isLatest(mine) else { return }
            await followUp()
        }
        let first = await applying.value
        await report(first)
        _ = try? await following.value
        guard first != .disconnected, booting, isLatest(mine), let second = await request(make, settle: confirmAfter) else { return }
        await report(second)
    }

    private func nextGeneration() -> Int {
        generation += 1
        return generation
    }

    private func isLatest(_ mine: Int) -> Bool { mine == generation }

    /// Runs `work` after every apply or exclusive work queued before it.
    public func exclusive<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await enqueue(work).value
    }

    /// `exclusive` for a setting being dragged: `work` reads the value when it runs. Returns false,
    /// without running it, when a write of the same setting is still waiting, since that one will
    /// take the new value. Behind a camera that hangs, a drag then costs one timeout, not dozens.
    public func latest(_ id: ControlID, _ work: @escaping @Sendable () async throws -> Void) async throws -> Bool {
        guard waiting.insert(id).inserted else { return false }
        try await enqueue {
            await self.starts(id)
            try await work()
        }.value
        return true
    }

    private func starts(_ id: ControlID) { waiting.remove(id) }

    private func enqueue<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) -> Task<T, Error> {
        let previous = tail
        let task = Task {
            await previous?.value
            return try await work()
        }
        tail = Task { _ = try? await task.value }
        return task
    }
}
