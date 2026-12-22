/// Tone distribution of a frame: luma, red, green and blue over 64 bins, dark to bright.
public struct ImageHistogram: Equatable, Sendable {
    public static let binCount = 64

    public private(set) var luma = [Int](repeating: 0, count: binCount)
    public private(set) var red = [Int](repeating: 0, count: binCount)
    public private(set) var green = [Int](repeating: 0, count: binCount)
    public private(set) var blue = [Int](repeating: 0, count: binCount)

    /// Levels where detail is lost, at each end.
    public static let crushedLevels = 0.0...15.0
    public static let burntLevels = 248.0...255.0

    private var pixels = 0, burnt = 0, crushed = 0

    /// Share of the pixels with at least one full colour: skin burns in red first.
    public var burntShare: Double { pixels == 0 ? 0 : Double(burnt) / Double(pixels) }
    /// Share of the pixels whose luma is close to black.
    public var crushedShare: Double { pixels == 0 ? 0 : Double(crushed) / Double(pixels) }

    public init() {}

    /// Adds one full-range BT.709 pixel.
    public mutating func add(y: UInt8, cb: UInt8, cr: UInt8) {
        let l = Double(y), b = Double(cb) - 128, r = Double(cr) - 128
        let redLevel = l + 1.5748 * r, greenLevel = l - 0.1873 * b - 0.4681 * r, blueLevel = l + 1.8556 * b
        luma[Self.bin(l)] += 1
        red[Self.bin(redLevel)] += 1
        green[Self.bin(greenLevel)] += 1
        blue[Self.bin(blueLevel)] += 1
        pixels += 1
        if max(redLevel, greenLevel, blueLevel) >= Self.burntLevels.lowerBound { burnt += 1 }
        if l <= Self.crushedLevels.upperBound { crushed += 1 }
    }

    /// Tallest bin, ends excluded: a clipped shadow or highlight would flatten the curves.
    public var displayPeak: Int {
        [luma, red, green, blue].flatMap { $0.dropFirst().dropLast() }.max() ?? 0
    }

    private static func bin(_ value: Double) -> Int {
        Int(min(255, max(0, value.rounded()))) * binCount / 256
    }
}
