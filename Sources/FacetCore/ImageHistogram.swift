/// Tone distribution of a frame: luma, red, green and blue over 64 bins, dark to bright.
public struct ImageHistogram: Equatable, Sendable {
    public static let binCount = 64

    public private(set) var luma = [Int](repeating: 0, count: binCount)
    public private(set) var red = [Int](repeating: 0, count: binCount)
    public private(set) var green = [Int](repeating: 0, count: binCount)
    public private(set) var blue = [Int](repeating: 0, count: binCount)

    public init() {}

    /// Adds one full-range BT.709 pixel.
    public mutating func add(y: UInt8, cb: UInt8, cr: UInt8) {
        let l = Double(y), b = Double(cb) - 128, r = Double(cr) - 128
        luma[Self.bin(l)] += 1
        red[Self.bin(l + 1.5748 * r)] += 1
        green[Self.bin(l - 0.1873 * b - 0.4681 * r)] += 1
        blue[Self.bin(l + 1.8556 * b)] += 1
    }

    /// Tallest bin, ends excluded: a clipped shadow or highlight would flatten the curves.
    public var displayPeak: Int {
        [luma, red, green, blue].flatMap { $0.dropFirst().dropLast() }.max() ?? 0
    }

    private static func bin(_ value: Double) -> Int {
        Int(min(255, max(0, value.rounded()))) * binCount / 256
    }
}
