// Stands in for FacetHardware, with the same public interface and no camera.
// When that interface changes, the render stops compiling: change it here too.
import AVFoundation
import FacetCore
import Foundation

public enum RefocusError: Error, Equatable { case cameraBusy, permissionDenied, disconnected }

public enum CameraActivity {
    public static func isRunning(deviceNamed: String) -> Bool { false }
}

@MainActor public final class DeviceMonitor {
    public static var current: DeviceMonitor?
    public let onChange: @MainActor (Bool) -> Void
    public init(profile: DeviceProfile, onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
        Self.current = self
    }
    public func start() {}
}

public final class IOKitUVCDevice: UVCDevice, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var values: [ControlID: Int] = [:]
    public static func open(profile: DeviceProfile) throws -> IOKitUVCDevice { IOKitUVCDevice() }
    public func read(_ spec: ControlSpec) throws -> Int { Self.lock.withLock { Self.values[spec.id] ?? spec.seed } }
    public func write(_ spec: ControlSpec, value: Int) throws { Self.lock.withLock { Self.values[spec.id] = value } }
}

public final class FrameGrabber: @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var frames = 0
    private let lease = CameraLease(open: {}, close: {})
    public init(deviceName: String) {}
    public func authorize() async throws {}
    public var frameCount: Int { Self.lock.withLock { Self.frames += 1; return Self.frames } }
    public var idleTime: Duration? { get async { await lease.idleTime } }
    public func start() async throws { try await lease.acquire() }
    public func stop() async { await lease.release() }
    public func nextFrame() async throws -> GrayImage { GrayImage(width: 1, height: 1, pixels: [0]) }
    public func faceLook() async throws -> Look? { Look(luma: 121, warmth: 0.07) }
    public func setTone(_ tone: Tone) {}

    /// Mid tones, plus a burnt window: one end of the histogram is lit, the other is not.
    public var histogram: ImageHistogram? {
        var histogram = ImageHistogram()
        for i in 0..<6000 {
            let t = Double(i) / 6000
            histogram.add(y: UInt8(60 + 130 * t * t + 30 * sin(t * 9)), cb: UInt8(118 + 8 * sin(t * 5)), cr: UInt8(136 + 9 * cos(t * 7)))
        }
        for _ in 0..<250 { histogram.add(y: 254, cb: 128, cr: 128) }
        return histogram
    }

    @MainActor public func makeToneLayer() -> AVSampleBufferDisplayLayer { AVSampleBufferDisplayLayer() }
    @MainActor public func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer()
        layer.backgroundColor = CGColor(red: 0.35, green: 0.45, blue: 0.5, alpha: 1)
        return layer
    }
}
