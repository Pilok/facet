import CoreGraphics

/// 8-bit luma image, row-major, no padding.
public struct GrayImage: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "pixel count must equal width × height")
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}

public enum Sharpness {
    /// Variance of the 4-neighbour Laplacian over `region`, given in normalized
    /// 0...1 coordinates with a top-left origin. Higher means sharper.
    public static func laplacianVariance(_ img: GrayImage, region: CGRect) -> Double {
        let r = region.standardized
        let x0 = max(1, Int((r.minX * Double(img.width)).rounded(.down)))
        let x1 = min(img.width - 1, Int((r.maxX * Double(img.width)).rounded(.up)))
        let y0 = max(1, Int((r.minY * Double(img.height)).rounded(.down)))
        let y1 = min(img.height - 1, Int((r.maxY * Double(img.height)).rounded(.up)))
        guard x0 < x1, y0 < y1 else { return 0 }

        let w = img.width
        var sum = 0.0, sumSquares = 0.0
        img.pixels.withUnsafeBufferPointer { p in
            for y in y0..<y1 {
                let row = y * w
                for x in x0..<x1 {
                    let i = row + x
                    let lap = 4 * Int(p[i]) - Int(p[i - 1]) - Int(p[i + 1]) - Int(p[i - w]) - Int(p[i + w])
                    let v = Double(lap)
                    sum += v
                    sumSquares += v * v
                }
            }
        }
        let n = Double((x1 - x0) * (y1 - y0))
        let mean = sum / n
        return max(0, sumSquares / n - mean * mean)
    }
}
