import CoreGraphics
import Testing
@testable import FacetCore

private func checkerboard(size: Int = 64, cell: Int = 8) -> GrayImage {
    var px = [UInt8](repeating: 0, count: size * size)
    for y in 0..<size { for x in 0..<size where ((x / cell) + (y / cell)) % 2 == 0 { px[y * size + x] = 255 } }
    return GrayImage(width: size, height: size, pixels: px)
}

private func boxBlur(_ img: GrayImage, radius: Int = 2) -> GrayImage {
    var out = img.pixels
    for y in 0..<img.height {
        for x in 0..<img.width {
            var sum = 0, n = 0
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let xx = x + dx, yy = y + dy
                    guard xx >= 0, yy >= 0, xx < img.width, yy < img.height else { continue }
                    sum += Int(img.pixels[yy * img.width + xx]); n += 1
                }
            }
            out[y * img.width + x] = UInt8(sum / n)
        }
    }
    return GrayImage(width: img.width, height: img.height, pixels: out)
}

private let full = CGRect(x: 0, y: 0, width: 1, height: 1)

@Test func sharpCheckerboardBeatsBlurred() {
    let sharp = checkerboard()
    let blurred = boxBlur(sharp)
    let a = Sharpness.laplacianVariance(sharp, region: full)
    let b = Sharpness.laplacianVariance(blurred, region: full)
    #expect(a > 4 * b)
    #expect(b > 0)
}

@Test func regionIsRespected() {
    let sharp = checkerboard()
    var px = sharp.pixels
    for y in 0..<64 { for x in 32..<64 { px[y * 64 + x] = 128 } }
    let img = GrayImage(width: 64, height: 64, pixels: px)
    let left = Sharpness.laplacianVariance(img, region: CGRect(x: 0, y: 0, width: 0.5, height: 1))
    let right = Sharpness.laplacianVariance(img, region: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
    #expect(left > right)
}

@Test func flatImageHasZeroSharpness() {
    let img = GrayImage(width: 16, height: 16, pixels: [UInt8](repeating: 90, count: 256))
    #expect(Sharpness.laplacianVariance(img, region: full) == 0)
}

@Test func tinyOrEmptyRegionReturnsZero() {
    let img = checkerboard()
    #expect(Sharpness.laplacianVariance(img, region: CGRect(x: 0.5, y: 0.5, width: 0, height: 0)) == 0)
    #expect(Sharpness.laplacianVariance(GrayImage(width: 2, height: 2, pixels: [0, 255, 255, 0]), region: full) == 0)
}
