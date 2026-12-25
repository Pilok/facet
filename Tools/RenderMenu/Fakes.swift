// Stands in for FacetHardware, with the same public interface and no camera.
// When that interface changes, the render stops compiling: change it here too.
import AVFoundation
import FacetCore
import Foundation

/// What the camera that is not there does, set by the scenario.
public final class FakeCamera: @unchecked Sendable {
    public enum Video: Sendable { case live, starting, denied, busy }
    public enum Scene: Sendable { case room, window, backlight }
    public struct Setup: Sendable {
        public var video: Video, scene: Scene, hasFace: Bool
        /// Writes to these are lost, as when the C1 ignores one.
        public var refused: Set<ControlID>
        /// Plugged in, but nobody answers.
        public var isSilent = false
        /// There before Facet starts.
        public var isPresent = true
        public init(video: Video = .live, scene: Scene = .window, hasFace: Bool = true, refused: Set<ControlID> = []) {
            self.video = video
            self.scene = scene
            self.hasFace = hasFace
            self.refused = refused
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current = Setup()
    nonisolated(unsafe) private static var values: [ControlID: Int] = [:]
    nonisolated(unsafe) private static var count = 0

    public static var setup: Setup {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
    public static func value(_ id: ControlID) -> Int? { lock.withLock { values[id] } }
    public static var writes: Int { lock.withLock { count } }

    static func read(_ spec: ControlSpec) -> Int { lock.withLock { values[spec.id] ?? spec.seed } }
    static func write(_ spec: ControlSpec, _ value: Int) {
        lock.withLock {
            count += 1
            if !current.refused.contains(spec.id) { values[spec.id] = value }
        }
    }
}

/// In memory: a suite would leave an empty file in ~/Library/Preferences.
public final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    public override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    public override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    public override func set(_ value: Int, forKey key: String) { values[key] = value }
    public override func set(_ value: Bool, forKey key: String) { values[key] = value }
}

public enum RefocusError: Error, Equatable { case cameraBusy, permissionDenied, disconnected }

public enum CameraActivity {
    public static func isRunning(modelID: String) -> Bool { false }
}

@MainActor public final class DeviceMonitor {
    public static var current: DeviceMonitor?
    public let onChange: @MainActor (Bool) -> Void
    public init(profile: DeviceProfile, onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
        Self.current = self
    }
    public func start() { if FakeCamera.setup.isPresent { onChange(true) } }
}

public final class IOKitUVCDevice: UVCDevice, @unchecked Sendable {
    public static func open(profile: DeviceProfile) throws -> IOKitUVCDevice {
        if FakeCamera.setup.isSilent { throw UVCError.disconnected }
        return IOKitUVCDevice()
    }
    public func read(_ spec: ControlSpec) throws -> Int { FakeCamera.read(spec) }
    public func write(_ spec: ControlSpec, value: Int) throws { FakeCamera.write(spec, value) }
}

public final class FrameGrabber: @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var frames = 0
    private let lease = CameraLease(open: {}, close: {})
    public init(modelID: String) {}
    public func authorize() async throws { if FakeCamera.setup.video == .denied { throw RefocusError.permissionDenied } }
    public var frameCount: Int { Self.lock.withLock { Self.frames += 1; return Self.frames } }
    public var idleTime: Duration? { get async { await lease.idleTime } }
    public func start() async throws {
        while FakeCamera.setup.video == .starting { try? await Task.sleep(for: .milliseconds(50)) }
        if FakeCamera.setup.video == .busy { throw RefocusError.cameraBusy }
        try await lease.acquire()
    }
    public func stop() async { await lease.release() }
    public func nextFrame() async throws -> GrayImage { GrayImage(width: 1, height: 1, pixels: [0]) }
    public func faceLook() async throws -> Look? { FakeCamera.setup.hasFace ? Look(luma: 121, warmth: 0.07) : nil }

    /// Mid tones. A window burns 4 % of the image; against the light, 12 % is lost in black as well.
    public var histogram: ImageHistogram? {
        if let measured = Self.picture?.histogram { return measured }
        var histogram = ImageHistogram()
        for i in 0..<6000 {
            let t = Double(i) / 6000
            histogram.add(y: UInt8(60 + 130 * t * t + 30 * sin(t * 9)), cb: UInt8(118 + 8 * sin(t * 5)), cr: UInt8(136 + 9 * cos(t * 7)))
        }
        let scene = FakeCamera.setup.scene
        if scene != .room { for _ in 0..<250 { histogram.add(y: 254, cb: 128, cr: 128) } }
        if scene == .backlight { for _ in 0..<850 { histogram.add(y: 4, cb: 128, cr: 128) } }
        return histogram
    }

    /// PICTURE=<file> puts a photo in place of the video, for pictures of the menu.
    private static let picture: (image: CGImage, histogram: ImageHistogram)? = {
        guard let path = ProcessInfo.processInfo.environment["PICTURE"], let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = 320, height = 180
        var pixels = [UInt8](repeating: 0, count: width * height * 4), histogram = ImageHistogram()
        CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let (r, g, b) = (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])), y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            histogram.add(y: UInt8(y), cb: UInt8(128 + (b - y) / 1.8556), cr: UInt8(128 + (r - y) / 1.5748))
        }
        return (image, histogram)
    }()

    @MainActor public func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer()
        layer.backgroundColor = CGColor(red: 0.35, green: 0.45, blue: 0.5, alpha: 1)
        layer.contents = Self.picture?.image
        layer.contentsGravity = .resizeAspectFill
        return layer
    }
}
