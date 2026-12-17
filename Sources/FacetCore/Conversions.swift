/// Conversions between raw UVC values and the values shown to the user.
public enum Conversions {
    /// The C1's exposure control maps raw 9 to 0 EV, one EV per step, brighter values lower.
    private static let exposureZero = 9
    /// Saturation is shown as an offset from its neutral raw value.
    private static let saturationNeutral = 50

    public static func ev(fromExposure raw: Int) -> Int { exposureZero - raw }
    public static func exposure(fromEV ev: Int) -> Int { exposureZero - ev }
    public static func offset(fromRaw raw: Int) -> Int { raw - saturationNeutral }
    public static func raw(fromOffset offset: Int) -> Int { offset + saturationNeutral }

    public static func clamp(_ v: Int, to spec: ControlSpec) -> Int {
        min(max(v, spec.range.lowerBound), spec.range.upperBound)
    }
}
