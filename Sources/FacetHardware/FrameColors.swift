import CoreVideo

/// Reads the colours of a full-range 420 bi-planar frame, the format `FrameGrabber` asks for.
enum FrameColors {
    /// Calls `add` with one chroma sample out of `step` in each direction, and the luma at the
    /// same place. `columns` and `rows` count chroma samples; the whole frame when left out.
    /// Returns false without calling `add` when the frame has another format.
    static func read(_ buffer: CVPixelBuffer, columns: Range<Int>? = nil, rows: Range<Int>? = nil, every step: Int,
                     add: (_ y: UInt8, _ cb: UInt8, _ cr: UInt8) -> Void) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(buffer) == 2,
              let lumaBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let chromaBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else { return false }
        let luma = lumaBase.assumingMemoryBound(to: UInt8.self), lumaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let chroma = chromaBase.assumingMemoryBound(to: UInt8.self), chromaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        let columns = columns ?? 0..<CVPixelBufferGetWidthOfPlane(buffer, 1)
        let rows = rows ?? 0..<CVPixelBufferGetHeightOfPlane(buffer, 1)
        for y in stride(from: rows.lowerBound, to: rows.upperBound, by: step) {
            for x in stride(from: columns.lowerBound, to: columns.upperBound, by: step) {
                let c = chroma + y * chromaRow + x * 2
                add(luma[2 * y * lumaRow + 2 * x], c[0], c[1])
            }
        }
        return true
    }
}
