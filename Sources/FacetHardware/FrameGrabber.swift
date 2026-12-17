@preconcurrency import AVFoundation
import Foundation
import FacetCore

public enum RefocusError: Error, Equatable {
    case cameraBusy, permissionDenied, disconnected
}

/// Reads luma frames from the camera for a short while. Holds the camera only between
/// `start()` and `stop()`.
public final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private static let downsample = 4

    private let deviceName: String
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "io.github.pilok.facet.frames")
    private let lock = NSLock()
    private var sequence = 0
    private var latest: GrayImage?

    public init(deviceName: String) {
        self.deviceName = deviceName
    }

    public func start() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw RefocusError.permissionDenied }
        default:
            throw RefocusError.permissionDenied
        }
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
        guard let device = devices.first(where: { $0.localizedName == deviceName }) else { throw RefocusError.disconnected }
        guard let input = try? AVCaptureDeviceInput(device: device) else { throw RefocusError.cameraBusy }

        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        guard session.canAddInput(input) else { session.commitConfiguration(); throw RefocusError.cameraBusy }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { session.commitConfiguration(); throw RefocusError.cameraBusy }
        session.addOutput(output)
        session.commitConfiguration()

        session.startRunning()
        // The first frame proves the camera is actually delivering.
        do { _ = try await nextFrame(timeout: .seconds(3)) } catch {
            stop()
            throw RefocusError.cameraBusy
        }
    }

    /// A frame captured after this call.
    public func nextFrame() async throws -> GrayImage {
        try await nextFrame(timeout: .seconds(1))
    }

    private func nextFrame(timeout: Duration) async throws -> GrayImage {
        let after = lock.withLock { sequence }
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if let frame = lock.withLock({ sequence > after ? latest : nil }) { return frame }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw RefocusError.disconnected
    }

    public func stop() {
        if session.isRunning { session.stopRunning() }
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0), height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let src = base.assumingMemoryBound(to: UInt8.self)
        let step = Self.downsample
        let w = width / step, h = height / step
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let row = src + (y * step) * rowBytes
            for x in 0..<w { pixels[y * w + x] = row[x * step] }
        }
        let image = GrayImage(width: w, height: h, pixels: pixels)
        lock.withLock { latest = image; sequence += 1 }
    }
}
