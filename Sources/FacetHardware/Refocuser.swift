import CoreGraphics
import Foundation
import Vision
import FacetCore

/// One-shot refocus: finds the face (or the centre) once, sweeps the lens, keeps the
/// sharpest position. The focus value from before the sweep is restored on failure.
public final class Refocuser: Sendable {
    private let device: UVCDevice
    private let profile: DeviceProfile
    private let grabber: FrameGrabber
    private let settle: Duration

    public init(device: UVCDevice, profile: DeviceProfile, grabber: FrameGrabber, settle: Duration) {
        self.device = device
        self.profile = profile
        self.grabber = grabber
        self.settle = settle
    }

    public func run() async throws -> Int {
        try await grabber.start()
        let result: Result<Int, any Error>
        do { result = .success(try await sweep()) } catch { result = .failure(error) }
        await grabber.stop()
        return try result.get()
    }

    private func sweep() async throws -> Int {
        let region = Self.region(in: try await grabber.nextFrame())
        do {
            return try await FocusController.refocus(device: device, profile: profile, settle: settle) { [grabber] in
                Sharpness.laplacianVariance(try await grabber.nextFrame(), region: region)
            }
        } catch UVCError.disconnected {
            throw RefocusError.disconnected
        }
    }

    /// Largest detected face expanded by 20 %, else the centred 40 % of the frame.
    /// Normalized, top-left origin.
    static func region(in frame: GrayImage) -> CGRect {
        let centre = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        guard let image = cgImage(frame) else { return centre }
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let face = request.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) else {
            return centre
        }
        let box = face.boundingBox  // bottom-left origin
        let topLeft = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
        return topLeft.insetBy(dx: -box.width * 0.1, dy: -box.height * 0.1)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private static func cgImage(_ frame: GrayImage) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(frame.pixels) as CFData) else { return nil }
        return CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: frame.width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
