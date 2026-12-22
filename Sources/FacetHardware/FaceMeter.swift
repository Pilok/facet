import CoreVideo
import FacetCore
import Vision

/// Finds the largest face of a frame and measures how it looks.
enum FaceMeter {
    /// `buffer` is full-range 420 bi-planar, as `FrameGrabber` asks for.
    static func look(in buffer: CVPixelBuffer) -> Look? {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
        guard let face = request.results?.map(\.boundingBox).max(by: { $0.width < $1.width }) else { return nil }

        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(buffer) == 2,
              let lumaBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let chromaBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else { return nil }
        let luma = lumaBase.assumingMemoryBound(to: UInt8.self), lumaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let chroma = chromaBase.assumingMemoryBound(to: UInt8.self), chromaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        let width = CVPixelBufferGetWidthOfPlane(buffer, 1), height = CVPixelBufferGetHeightOfPlane(buffer, 1)

        let area = LookMeter.area(ofFace: face)
        let columns = pixels(area.minX, area.maxX, of: width), rows = pixels(area.minY, area.maxY, of: height)
        var meter = LookMeter()
        for y in stride(from: rows.lowerBound, to: rows.upperBound, by: 3) {
            for x in stride(from: columns.lowerBound, to: columns.upperBound, by: 3) {
                let c = chroma + y * chromaRow + x * 2
                meter.add(y: luma[2 * y * lumaRow + 2 * x], cb: c[0], cr: c[1])
            }
        }
        return meter.look
    }

    /// A face at the edge of the image has a box that goes past it.
    private static func pixels(_ from: Double, _ to: Double, of size: Int) -> Range<Int> {
        let low = min(size, max(0, Int(from * Double(size)))), high = min(size, max(0, Int(to * Double(size))))
        return low..<max(low, high)
    }
}
