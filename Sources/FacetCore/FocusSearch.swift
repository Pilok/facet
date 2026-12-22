public enum FocusSearchError: Error, Equatable {
    /// Every position scored about the same (dark or featureless scene): no position
    /// is better than another, so none is kept.
    case noContrast
}

/// Two-pass search for the focus position that maximizes a sharpness measure.
public enum FocusSearch {
    public static let defaultRange = 0...255
    static let coarseStep = 16
    static let fineSpan = 16
    static let fineStep = 4
    /// Relative spread below which the scene is judged featureless.
    static let minimumContrast = 0.1
    /// Best score below which there is nothing to focus on. Measured on the C1: under 0.1
    /// with the lens covered, 25 on a fully blurred face, about 445 in focus.
    static let minimumScore = 5.0

    /// Every 16 from the start of the range, then its end so the far end is always tried.
    public static func coarsePositions(in focusRange: ClosedRange<Int> = defaultRange) -> [Int] {
        var positions = Array(stride(from: focusRange.lowerBound, through: focusRange.upperBound, by: coarseStep))
        if positions.last != focusRange.upperBound { positions.append(focusRange.upperBound) }
        return positions
    }

    /// `around` ± 16 in steps of 4, clamped to the focus range, without duplicates.
    public static func finePositions(around center: Int, in focusRange: ClosedRange<Int> = defaultRange) -> [Int] {
        var seen = Set<Int>()
        return stride(from: center - fineSpan, through: center + fineSpan, by: fineStep)
            .map { min(max($0, focusRange.lowerBound), focusRange.upperBound) }
            .filter { seen.insert($0).inserted }
    }

    /// Measures every coarse position, then the fine positions around the best one,
    /// never measuring the same position twice. Returns the sharpest position.
    /// Throws `noContrast` when the best score is close to zero (covered lens, dark room)
    /// or when the best and worst scores are within 10 % of the best.
    /// Any error thrown by `measure` aborts the search and is rethrown.
    public static func run(in range: ClosedRange<Int> = defaultRange, measure: (Int) async throws -> Double) async throws -> Int {
        var scores: [Int: Double] = [:]
        func best() -> Int {
            scores.max { a, b in a.value < b.value || (a.value == b.value && a.key > b.key) }!.key
        }
        for x in coarsePositions(in: range) { scores[x] = try await measure(x) }
        for x in finePositions(around: best(), in: range) where scores[x] == nil { scores[x] = try await measure(x) }
        let top = scores[best()]!, bottom = scores.values.min()!
        guard top >= minimumScore, top - bottom > minimumContrast * top else { throw FocusSearchError.noContrast }
        return best()
    }
}

/// Drives a focus search on a real device: moves the lens, waits for it to settle,
/// measures, then leaves the lens on the best position. On any failure the focus
/// value read at the start is written back before the error is rethrown.
public enum FocusController {
    /// Makes the camera's own autofocus run again. Switching it off and on is not enough
    /// (measured on the C1: nothing moves while the image is roughly sharp), so the lens is
    /// first sent to the end of its range. Autofocus is switched back on even on failure.
    public static func restartAutofocus(device: UVCDevice, profile: DeviceProfile, settle: Duration) async throws {
        guard let spec = profile.spec(.focus), let mode = spec.autoMode, let modeSpec = profile.spec(mode) else {
            throw UVCError.unsupported
        }
        do {
            try device.write(modeSpec, value: 0)
            try device.write(spec, value: spec.range.lowerBound)
            if settle > .zero { try await Task.sleep(for: settle) }
        } catch {
            try? handBack(modeSpec, on: device)
            throw error
        }
        try handBack(modeSpec, on: device)
    }

    /// Read back and retried once: a lost write would leave the image blurred.
    private static func handBack(_ mode: ControlSpec, on device: UVCDevice) throws {
        for _ in 0..<2 {
            try device.write(mode, value: 1)
            if try device.read(mode) == 1 { return }
        }
        throw UVCError.unsupported
    }

    public static func refocus(
        device: UVCDevice,
        profile: DeviceProfile,
        settle: Duration,
        measure: () async throws -> Double
    ) async throws -> Int {
        guard let spec = profile.spec(.focus) else { throw UVCError.unsupported }
        // A focus auto mode left on would make the camera refuse every position.
        if let mode = spec.autoMode, let modeSpec = profile.spec(mode) {
            try device.write(modeSpec, value: 0)
        }
        let start = try device.read(spec)
        do {
            let best = try await FocusSearch.run(in: spec.range) { position in
                try device.write(spec, value: position)
                if settle > .zero { try await Task.sleep(for: settle) }
                return try await measure()
            }
            try device.write(spec, value: best)
            return best
        } catch {
            try? device.write(spec, value: start)
            throw error
        }
    }
}
