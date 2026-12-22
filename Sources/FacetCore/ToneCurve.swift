/// Shadows and highlights, -100 to 100. The camera has no such setting: Facet works on the image.
public struct Tone: Equatable, Sendable {
    public static let range = -100...100

    public let shadows: Int
    public let highlights: Int

    public init(shadows: Int = 0, highlights: Int = 0) {
        self.shadows = min(100, max(-100, shadows))
        self.highlights = min(100, max(-100, highlights))
    }

    public var isNeutral: Bool { shadows == 0 && highlights == 0 }
}

/// What a tone does to each luma level, and to the colour that goes with it.
///
/// Shadows act around level 64 and highlights around level 191; black and white do not move.
/// The strengths keep the curve rising for every pair of settings.
public struct ToneCurve: Sendable {
    /// Lifting shadows and calming highlights share the middle of the curve: stronger, it would go flat there.
    private static let recovery = 1.6
    /// The other way pushes levels against black or white: 1 would merge them.
    private static let push = 0.9
    /// Colour noise shows first in lifted shadows.
    private static let maxChromaGain = 2.0

    public let luma: [UInt8]
    /// 256ths, per original luma level.
    private let chromaGain: [Int32]

    public init(_ tone: Tone) {
        let shadows = Double(tone.shadows) / 100, highlights = Double(tone.highlights) / 100
        let lift = shadows * (shadows > 0 ? Self.recovery : Self.push)
        let gain = highlights * (highlights < 0 ? Self.recovery : Self.push)
        var luma: [UInt8] = [], chromaGain: [Int32] = []
        for level in 0...255 {
            let x = Double(level) / 255, dark = 1 - x
            let y = x + lift * x * dark * dark * dark + gain * x * x * x * dark
            luma.append(UInt8(min(255, max(0, (y * 255).rounded()))))
            chromaGain.append(Int32((256 * (level == 0 ? 1 : min(Self.maxChromaGain, y / x))).rounded()))
        }
        self.luma = luma
        self.chromaGain = chromaGain
    }

    /// `y` is the luma level before the change.
    @inline(__always)
    public func chroma(_ value: UInt8, y: Int) -> UInt8 {
        UInt8(min(255, max(0, 128 + ((Int32(value) - 128) * chromaGain[y] + 128) >> 8)))
    }
}
