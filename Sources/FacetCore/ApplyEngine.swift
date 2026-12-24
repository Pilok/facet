public enum ApplyOutcome: Equatable, Sendable {
    case ok
    /// Controls whose read-back value still differs after one retry, in profile order.
    case mismatched([ControlID])
    case disconnected
}

/// Writes a preset to the camera and verifies every value by reading it back.
public enum ApplyEngine {
    private struct Disconnected: Error {}

    public static func apply(_ preset: Preset, powerLine: PowerLine, profile: DeviceProfile, to device: UVCDevice) -> ApplyOutcome {
        let targets = targets(for: preset, powerLine: powerLine, profile: profile)
        do {
            var mismatched = try writeAndVerify(targets, on: device)
            if !mismatched.isEmpty {
                mismatched = try writeAndVerify(targets.filter { mismatched.contains($0.spec.id) }, on: device)
            }
            return mismatched.isEmpty ? .ok : .mismatched(mismatched)
        } catch {
            return .disconnected
        }
    }

    /// Controls to write, in profile order, with values clamped to each control's range.
    /// Controls absent from the preset are left alone, except `alwaysApplied` ones, which
    /// fall back to their seed. The power line filter follows the Mac, whatever the preset
    /// holds. A manual control whose auto mode stays on is skipped: the camera would refuse it.
    static func targets(for preset: Preset, powerLine: PowerLine, profile: DeviceProfile) -> [(spec: ControlSpec, value: Int)] {
        var values = preset.values
        values[.powerLine] = powerLine.rawValue
        let planned: [(spec: ControlSpec, value: Int)] = profile.controls.compactMap { spec in
            guard let value = values[spec.id] ?? (spec.alwaysApplied ? spec.seed : nil) else { return nil }
            return (spec, Conversions.clamp(value, to: spec))
        }
        let autoOn = Set(planned.filter { $0.value != 0 }.map(\.spec.id))
        return planned.filter { target in
            guard let mode = target.spec.autoMode else { return true }
            return !autoOn.contains(mode)
        }
    }

    /// Returns the ids whose read-back differs. Throws only on disconnection.
    private static func writeAndVerify(_ targets: [(spec: ControlSpec, value: Int)], on device: UVCDevice) throws -> [ControlID] {
        var mismatched: [ControlID] = []
        for (spec, value) in targets {
            do {
                try device.write(spec, value: value)
                if try device.read(spec) != value { mismatched.append(spec.id) }
            } catch UVCError.disconnected {
                throw Disconnected()
            } catch {
                mismatched.append(spec.id)
            }
        }
        return mismatched
    }
}
