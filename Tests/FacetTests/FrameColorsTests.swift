import CoreVideo
import Testing
@testable import FacetHardware

/// 16 x 8 pixels, so 8 x 4 chroma samples: luma = 10 * row + column, blue = column, red = row.
private func frame(_ format: OSType = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, 16, 8, format, nil, &made)
    let buffer = made!
    guard CVPixelBufferGetPlaneCount(buffer) == 2 else { return buffer }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!.assumingMemoryBound(to: UInt8.self)
    let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<8 { for x in 0..<16 { luma[y * CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) + x] = UInt8(10 * y + x) } }
    for y in 0..<4 { for x in 0..<8 {
        let c = chroma + y * CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) + 2 * x
        c[0] = UInt8(x); c[1] = UInt8(y)
    } }
    return buffer
}

@Test func lumaAndChromaComeFromTheSamePlace() {
    var seen: [[UInt8]] = []
    #expect(FrameColors.read(frame(), every: 3) { seen.append([$0, $1, $2]) })
    #expect(seen == [[0, 0, 0], [6, 3, 0], [12, 6, 0], [60, 0, 3], [66, 3, 3], [72, 6, 3]])
}

@Test func onlyTheAreaAskedForIsRead() {
    var seen: [[UInt8]] = []
    #expect(FrameColors.read(frame(), columns: 2..<4, rows: 1..<2, every: 1) { seen.append([$0, $1, $2]) })
    #expect(seen == [[24, 2, 1], [26, 3, 1]])
}

@Test func anotherFormatIsRefused() {
    #expect(!FrameColors.read(frame(kCVPixelFormatType_32BGRA), every: 1) { _, _, _ in Issue.record("read") })
}
