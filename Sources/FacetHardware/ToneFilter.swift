import Accelerate
import CoreMedia
import CoreVideo
import FacetCore

/// Applies a tone curve to whole frames (420 biplanar, full range). Used by one queue at a time.
final class ToneFilter {
    private var pool: CVPixelBufferPool?
    private var size = (width: 0, height: 0)

    /// A new frame; the camera's frame is left as it is, other parts of Facet measure it.
    func apply(_ curve: ToneCurve, to source: CVPixelBuffer) -> CVPixelBuffer? {
        guard CVPixelBufferGetPixelFormatType(source) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
              let result = makeBuffer(like: source) else { return nil }
        CVBufferPropagateAttachments(source, result)
        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(result, [])
        defer {
            CVPixelBufferUnlockBaseAddress(result, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }
        var luma = Self.plane(0, of: source), newLuma = Self.plane(0, of: result)
        guard luma.data != nil, newLuma.data != nil,
              vImageTableLookUp_Planar8(&luma, &newLuma, curve.luma, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }

        let chroma = Self.plane(1, of: source), newChroma = Self.plane(1, of: result)
        guard chroma.data != nil, newChroma.data != nil else { return nil }
        for y in 0..<Int(chroma.height) {
            let lumaRow = (luma.data + 2 * y * luma.rowBytes).assumingMemoryBound(to: UInt8.self)
            let from = (chroma.data + y * chroma.rowBytes).assumingMemoryBound(to: UInt8.self)
            let to = (newChroma.data + y * newChroma.rowBytes).assumingMemoryBound(to: UInt8.self)
            for x in 0..<Int(chroma.width) {
                let level = Int(lumaRow[2 * x])
                to[2 * x] = curve.chroma(from[2 * x], y: level)
                to[2 * x + 1] = curve.chroma(from[2 * x + 1], y: level)
            }
        }
        return result
    }

    private static func plane(_ index: Int, of buffer: CVPixelBuffer) -> vImage_Buffer {
        vImage_Buffer(data: CVPixelBufferGetBaseAddressOfPlane(buffer, index),
                      height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(buffer, index)),
                      width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(buffer, index)),
                      rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, index))
    }

    private func makeBuffer(like source: CVPixelBuffer) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(source), height = CVPixelBufferGetHeight(source)
        if pool == nil || size != (width, height) {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            pool = nil
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
            size = (width, height)
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }
}

extension CMSampleBuffer {
    /// To show at once, whatever the clock.
    static func immediate(_ image: CVPixelBuffer) -> CMSampleBuffer? {
        guard let format = try? CMVideoFormatDescription(imageBuffer: image),
              let sample = try? CMSampleBuffer(imageBuffer: image, formatDescription: format,
                                               sampleTiming: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)),
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true), CFArrayGetCount(attachments) > 0
        else { return nil }
        let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        return sample
    }
}
