import CoreGraphics

/// Measures a `Look` from full-range BT.709 pixels.
public struct LookMeter: Sendable {
    private var luma = 0.0, cb = 0.0, cr = 0.0, count = 0.0

    public init() {}

    public mutating func add(y: UInt8, cb: UInt8, cr: UInt8) {
        luma += Double(y); self.cb += Double(cb) - 128; self.cr += Double(cr) - 128; count += 1
    }

    /// `nil` until a pixel was added.
    public var look: Look? {
        guard count > 0 else { return nil }
        let y = luma / count
        let red = max(1, y + 1.5748 * cr / count), blue = max(1, y + 1.8556 * cb / count)
        return Look(luma: y, warmth: log2(red / blue))
    }

    /// The middle of a face box, without hair and background. Takes Vision's normalized box
    /// (origin at the bottom left) and returns a normalized rect with its origin at the top left.
    public static func area(ofFace box: CGRect) -> CGRect {
        let middle = box.insetBy(dx: box.width * 0.2, dy: box.height * 0.2)
        return CGRect(x: middle.minX, y: 1 - middle.maxY, width: middle.width, height: middle.height)
    }
}

extension Look {
    /// Median of each value, `nil` when there are none.
    public static func median(of looks: [Look]) -> Look? {
        guard !looks.isEmpty else { return nil }
        let middle = looks.count / 2
        return Look(luma: looks.map(\.luma).sorted()[middle], warmth: looks.map(\.warmth).sorted()[middle])
    }
}
