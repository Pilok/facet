/// Coalesces bursts of apply requests (rapid replug, plug during launch):
/// each request waits `settle`, and only the latest one of a burst applies.
/// Applies never overlap.
public actor ApplyScheduler {
    private let settle: Duration
    private let apply: @Sendable (Preset) async -> ApplyOutcome
    private var generation = 0
    private var running: Task<ApplyOutcome, Never>?

    public init(settle: Duration, apply: @escaping @Sendable (Preset) async -> ApplyOutcome) {
        self.settle = settle
        self.apply = apply
    }

    /// Returns the outcome, or `nil` when a newer request superseded this one.
    public func request(_ preset: Preset) async -> ApplyOutcome? {
        generation += 1
        let mine = generation
        try? await Task.sleep(for: settle)
        guard mine == generation else { return nil }
        let previous = running
        let apply = self.apply
        let task = Task {
            _ = await previous?.value
            return await apply(preset)
        }
        running = task
        return await task.value
    }
}
