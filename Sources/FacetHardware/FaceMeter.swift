import CoreVideo
import FacetCore
import Vision

/// Finds the largest face of a frame and measures how it looks.
enum FaceMeter {
    static func look(in buffer: CVPixelBuffer) -> Look? {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
        guard let face = request.results?.map(\.boundingBox).max(by: { $0.width < $1.width }) else { return nil }

        let area = LookMeter.area(ofFace: face)
        let columns = pixels(area.minX, area.maxX, of: CVPixelBufferGetWidthOfPlane(buffer, 1))
        let rows = pixels(area.minY, area.maxY, of: CVPixelBufferGetHeightOfPlane(buffer, 1))
        var meter = LookMeter()
        guard FrameColors.read(buffer, columns: columns, rows: rows, every: 3, add: { meter.add(y: $0, cb: $1, cr: $2) }) else { return nil }
        return meter.look
    }

    /// A face at the edge of the image has a box that goes past it.
    private static func pixels(_ from: Double, _ to: Double, of size: Int) -> Range<Int> {
        let low = min(size, max(0, Int(from * Double(size)))), high = min(size, max(0, Int(to * Double(size))))
        return low..<max(low, high)
    }
}
