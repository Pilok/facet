@preconcurrency import AVFoundation
import Foundation
import FacetCore

public enum RefocusError: Error, Equatable {
    case cameraBusy, permissionDenied, disconnected
}

/// The camera's video, shared by the preview, the histogram and Refocus. Holds the camera
/// only between the first `start()` and the last `stop()`; calls must be paired.
public final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private static let downsample = 4
    /// One frame out of three feeds the histogram, about 10 per second.
    private static let histogramInterval = 3

    private let deviceName: String
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "io.github.pilok.facet.frames")
    private let lock = NSLock()
    private var sequence = 0
    private var latest: GrayImage?
    private var latestHistogram: ImageHistogram?
    /// The next frame is kept whole when somebody asks for it.
    private var wantsWholeFrame = false
    private var wholeFrame: WholeFrame?
    private let toneFilter = ToneFilter()
    private var toneCurve: ToneCurve?
    private var toneOutput: AVSampleBufferVideoRenderer?
    private var lease: CameraLease!

    public init(deviceName: String) {
        self.deviceName = deviceName
        super.init()
        lease = CameraLease(open: { [unowned self] in try open() }, close: { [unowned self] in close() })
    }

    /// Grows with every frame; a value that stays put means the video has stopped.
    public var frameCount: Int { lock.withLock { sequence } }
    public var histogram: ImageHistogram? { lock.withLock { latestHistogram } }

    /// Create it once the camera is running: attaching a layer waits for a session that is starting.
    @MainActor public func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        AVCaptureVideoPreviewLayer(session: session)
    }

    /// Shows the frames changed by `setTone`, and nothing while the tone is neutral.
    @MainActor public func makeToneLayer() -> AVSampleBufferDisplayLayer {
        let layer = AVSampleBufferDisplayLayer()
        let renderer = layer.sampleBufferRenderer
        lock.withLock { toneOutput = renderer }
        return layer
    }

    /// Changes the tone layer and the histogram only: focus and face measures keep the camera's own image.
    public func setTone(_ tone: Tone) {
        let output = lock.withLock {
            toneCurve = tone.isNeutral ? nil : ToneCurve(tone)
            return tone.isNeutral ? toneOutput : nil
        }
        output?.flush(removingDisplayedImage: true)
    }

    /// Asks for camera access the first time.
    public func authorize() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw RefocusError.permissionDenied }
        default:
            throw RefocusError.permissionDenied
        }
    }

    /// Time since the camera was last open here, `nil` while it is.
    public var idleTime: Duration? { get async { await lease.idleTime } }

    public func start() async throws {
        try await authorize()
        try await lease.acquire()
        // The first frame proves the camera is actually delivering.
        do { _ = try await nextFrame(timeout: .seconds(3)) } catch {
            await stop()
            throw RefocusError.cameraBusy
        }
    }

    public func stop() async {
        await lease.release()
    }

    private func open() throws {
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
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            session.commitConfiguration()
            throw RefocusError.cameraBusy
        }
        session.addOutput(output)
        session.commitConfiguration()
        session.startRunning()
    }

    private func close() {
        if session.isRunning { session.stopRunning() }
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
        lock.withLock { latest = nil; latestHistogram = nil; wantsWholeFrame = false; wholeFrame = nil }
    }

    /// A frame captured after this call.
    public func nextFrame() async throws -> GrayImage {
        try await nextFrame(timeout: .seconds(1))
    }

    /// How the largest face looks in a frame captured after this call, `nil` without a face.
    public func faceLook() async throws -> Look? {
        lock.withLock { wantsWholeFrame = true; wholeFrame = nil }
        defer { lock.withLock { wantsWholeFrame = false; wholeFrame = nil } }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while clock.now < deadline {
            if let frame = lock.withLock({ wholeFrame }) {
                // Off the frame queue: the first detection loads Vision's model.
                return await Task.detached { FaceMeter.look(in: frame.buffer) }.value
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw RefocusError.disconnected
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

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.withLock { if wantsWholeFrame { wholeFrame = WholeFrame(buffer: buffer); wantsWholeFrame = false } }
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
        let count = lock.withLock { latest = image; sequence += 1; return sequence }
        let toned = showToned(buffer)
        if count % Self.histogramInterval == 0, let histogram = Self.histogram(of: toned ?? buffer) {
            lock.withLock { latestHistogram = histogram }
        }
    }

    private func showToned(_ buffer: CVPixelBuffer) -> CVPixelBuffer? {
        let (curve, output) = lock.withLock { (toneCurve, toneOutput) }
        guard let curve, let toned = toneFilter.apply(curve, to: buffer) else { return nil }
        if let output, let sample = CMSampleBuffer.immediate(toned) {
            if output.status == .failed { output.flush() }
            output.enqueue(sample)
        }
        return toned
    }

    /// Reads one chroma sample out of four in each direction (one pixel in eight each way).
    private static func histogram(of buffer: CVPixelBuffer) -> ImageHistogram? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(buffer) == 2,
              let lumaBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let chromaBase = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else { return nil }
        let luma = lumaBase.assumingMemoryBound(to: UInt8.self), lumaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let chroma = chromaBase.assumingMemoryBound(to: UInt8.self), chromaRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        var histogram = ImageHistogram()
        for y in stride(from: 0, to: CVPixelBufferGetHeightOfPlane(buffer, 1), by: 4) {
            for x in stride(from: 0, to: CVPixelBufferGetWidthOfPlane(buffer, 1), by: 4) {
                let c = chroma + y * chromaRow + x * 2
                histogram.add(y: luma[2 * y * lumaRow + 2 * x], cb: c[0], cr: c[1])
            }
        }
        return histogram
    }
}

/// Read only, by one task at a time.
private struct WholeFrame: @unchecked Sendable { let buffer: CVPixelBuffer }
