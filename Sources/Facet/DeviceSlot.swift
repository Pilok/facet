import FacetCore
import FacetHardware
import Foundation

/// Holds the open camera handle. Touched only from work queued on `ApplyScheduler`,
/// which runs one item at a time; the lock covers `reset()` from the main actor.
final class DeviceSlot: @unchecked Sendable {
    private let profile: DeviceProfile
    private let lock = NSLock()
    private var handle: IOKitUVCDevice?

    init(profile: DeviceProfile) { self.profile = profile }

    func device() throws -> IOKitUVCDevice {
        try lock.withLock {
            if let handle { return handle }
            let opened = try IOKitUVCDevice.open(profile: profile)
            handle = opened
            return opened
        }
    }

    func reset() { lock.withLock { handle = nil } }

    func write(_ spec: ControlSpec, value: Int) throws {
        do { try device().write(spec, value: value) } catch UVCError.disconnected { reset(); throw UVCError.disconnected }
    }

    func apply(_ preset: Preset, powerLine: PowerLine) -> ApplyOutcome {
        guard let device = try? device() else { return .disconnected }
        let outcome = ApplyEngine.apply(preset, powerLine: powerLine, profile: profile, to: device)
        if outcome == .disconnected { reset() }
        return outcome
    }
}
