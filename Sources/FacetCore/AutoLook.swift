/// How a face looks: mean luma (0 to 255) and warmth, log2 of red over blue.
public struct Look: Codable, Equatable, Sendable {
    public var luma: Double
    public var warmth: Double
    public init(luma: Double, warmth: Double) { self.luma = luma; self.warmth = warmth }
}

/// Brings a face back to a chosen look by small corrections of the camera's settings.
///
/// Brightness is the fine adjustment. When it reaches the end of its allowance, exposure moves
/// one step and brightness gives back what the step should bring. Warmth is corrected once luma
/// is right or cannot get closer. Call it with a settled image each time.
public struct AutoLook: Sendable {
    /// Luma levels gained per brightness unit, measured on the C1.
    private static let lumaPerBrightness = 1.35
    /// Share of the luma error corrected at once: less than all, or noise makes brightness swing for ever.
    private static let damping = 0.5
    /// Kelvin per unit of warmth. The C1 needs 600 to 1000 K; the low side avoids overshoot.
    private static let kelvinPerWarmth = 700.0
    /// A correction starts beyond `start` and ends within `stop`. Noise on a still face is ±5 and ±0.04.
    private static let lumaBand = (start: 12.0, stop: 6.0)
    private static let warmthBand = (start: 0.15, stop: 0.08)
    /// Small enough not to show as a jump during a call.
    private static let maxBrightnessStep = 5
    private static let maxKelvinStep = 100
    /// Brightness lifts the blacks, so it stays near the base preset.
    private static let brightnessAllowance = 45
    /// Luma change that shows the light has moved, so a rejected exposure step may be tried again.
    private static let sceneChange = 25.0
    /// Share of the face's luma that one brighter exposure step adds: one EV through a display gamma.
    private static let lumaPerExposureStep = 0.37
    /// Outside, too many pixels are clipped for a usable colour.
    private static let usableLuma = 25.0...230.0

    private let target: Look
    private let base: Preset
    private let profile: DeviceProfile
    private var correctingLuma = false
    private var correctingWarmth = false
    /// The last exposure step: where it started and how the face looked there.
    private var lastStep: (from: Int, to: Int, luma: Double)?
    /// A step that had to be undone: neither side reaches the target.
    private var rejected: (from: Int, to: Int, luma: Double)?

    public init(target: Look, base: Preset, profile: DeviceProfile) {
        self.target = target
        self.base = base
        self.profile = profile
    }

    /// The values to write next. Empty when the look is right or cannot be improved.
    public mutating func correction(for look: Look, current: [ControlID: Int]) -> [ControlID: Int] {
        let lumaError = target.luma - look.luma
        correctingLuma = abs(lumaError) > (correctingLuma ? Self.lumaBand.stop : Self.lumaBand.start)
        if correctingLuma {
            let change = lumaCorrection(error: lumaError, luma: look.luma, current: current)
            if !change.isEmpty || !Self.usableLuma.contains(look.luma) { return change }
        } else {
            // The last exposure step served its purpose: undoing it later is not a rejection.
            lastStep = nil
        }

        let warmthError = target.warmth - look.warmth
        correctingWarmth = abs(warmthError) > (correctingWarmth ? Self.warmthBand.stop : Self.warmthBand.start)
        guard correctingWarmth, let spec = profile.spec(.whiteBalance), let kelvin = current[.whiteBalance] else { return [:] }
        let step = Self.limited(warmthError * Self.kelvinPerWarmth, to: Self.maxKelvinStep)
        return changed(spec, from: kelvin, to: kelvin + step)
    }

    private mutating func lumaCorrection(error: Double, luma: Double, current: [ControlID: Int]) -> [ControlID: Int] {
        guard let spec = profile.spec(.brightness), let exposureSpec = profile.spec(.exposure),
              let brightness = current[.brightness], let exposure = current[.exposure] else { return [:] }
        let middle = base.values[.brightness] ?? spec.seed
        let low = max(spec.range.lowerBound, middle - Self.brightnessAllowance)
        let high = min(spec.range.upperBound, middle + Self.brightnessAllowance)
        let step = Self.limited(error * Self.damping / Self.lumaPerBrightness, to: Self.maxBrightnessStep)
        let next = min(high, max(low, brightness + step))
        if next != brightness { return [.brightness: next] }

        // Raw exposure goes down as the image gets brighter.
        let to = exposure + (error > 0 ? -1 : 1)
        guard exposureSpec.range.contains(to) else { return [:] }
        if let rejected, rejected.from == exposure, rejected.to == to, abs(rejected.luma - luma) < Self.sceneChange { return [:] }
        if let lastStep, lastStep.from == to, lastStep.to == exposure {
            // Coming straight back: remember it, and start from the brightness that suited best there.
            rejected = lastStep
            self.lastStep = nil
            return [.exposure: to, .brightness: error > 0 ? low : high]
        }
        lastStep = (exposure, to, luma)
        let share = error > 0 ? Self.lumaPerExposureStep : 1 / (1 + Self.lumaPerExposureStep) - 1
        let gain = share * max(0, luma - Self.lumaPerBrightness * Double(brightness - middle))
        let offset = brightness - Int((gain / Self.lumaPerBrightness).rounded())
        return [.exposure: to, .brightness: min(high, max(low, offset))]
    }

    private func changed(_ spec: ControlSpec, from old: Int, to new: Int) -> [ControlID: Int] {
        let value = Conversions.clamp(new, to: spec)
        return value == old ? [:] : [spec.id: value]
    }

    /// Rounded, never zero, at most `limit` either way.
    private static func limited(_ value: Double, to limit: Int) -> Int {
        let size = min(Double(limit), max(1, abs(value).rounded()))
        return value < 0 ? -Int(size) : Int(size)
    }
}
