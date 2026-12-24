import FacetCore
import FacetHardware
import Foundation
import os

/// Runs the camera while the menu is open and the C1 is connected, and publishes the histogram.
/// Separate from `AppModel` so that ten updates a second redraw only the preview.
@MainActor
final class PreviewModel: ObservableObject {
    enum State: Equatable { case off, booting, starting, live, denied, busy }

    /// Time a camera that was just plugged in is left alone. Opened after half a second, the C1 sent
    /// six frames, then left USB with its cable in place and took 13 s to come back.
    nonisolated static let bootTime: Duration = .seconds(5)
    /// Right after a plug-in the camera answers on USB before macOS lists it as a video device.
    nonisolated static let retryDelay: Duration = .milliseconds(500)
    nonisolated static let histogramPeriod: Duration = .milliseconds(100)
    /// Polls without a new frame, or after a failure, before the camera is opened again (2 s).
    nonisolated static let pollsBeforeRetry = 20

    @Published private(set) var state: State = .off
    @Published private(set) var histogram: ImageHistogram?
    /// Prototype: seen in the preview only, forgotten when Facet quits.
    @Published var tone = Tone() { didSet { updateTone() } }

    let grabber: FrameGrabber
    private var wanted = false
    private var bootEnds = ContinuousClock.now
    private var worker: Task<Void, Never>?

    init(grabber: FrameGrabber) { self.grabber = grabber }

    func setWanted(_ wanted: Bool) {
        guard wanted != self.wanted else { return }
        self.wanted = wanted
        updateTone()
        if worker == nil { worker = Task { await run(); worker = nil } }
    }

    /// Not for a camera that was already there, as at launch or after a wake: it has booted.
    func cameraPluggedIn() { bootEnds = .now + Self.bootTime }

    /// Nobody sees the frames while the menu is closed.
    private func updateTone() { grabber.setTone(wanted ? tone : Tone()) }

    /// One loop owns the camera: opening and closing never overlap, whatever the menu does.
    private func run() async {
        while wanted {
            if .now < bootEnds {
                if state != .booting { state = .booting }
                await poll()
                continue
            }
            if state != .busy { state = .starting }
            do {
                try await grabber.authorize()
                // The menu closes behind the permission prompt.
                guard wanted else { break }
                try await grabber.start()
            } catch RefocusError.disconnected {
                try? await Task.sleep(for: Self.retryDelay)
                continue
            } catch RefocusError.permissionDenied {
                state = .denied
                while wanted { await poll() }
                continue
            } catch {
                state = .busy
                for _ in 0..<Self.pollsBeforeRetry where wanted { await poll() }
                continue
            }
            state = .live
            let firstFrame = grabber.frameCount
            Logger.camera.notice("video on")
            await follow()
            Logger.camera.notice("video off after \(self.grabber.frameCount - firstFrame, privacy: .public) frames, \(self.wanted ? "frozen" : "no longer needed", privacy: .public)")
            state = .off
            histogram = nil
            await grabber.stop()
        }
        state = .off
    }

    /// Until the menu closes or the video stops, as after a quick unplug and replug.
    private func follow() async {
        var lastFrame = grabber.frameCount, stalled = 0
        while wanted, stalled < Self.pollsBeforeRetry {
            histogram = grabber.histogram
            await poll()
            let frame = grabber.frameCount
            stalled = frame == lastFrame ? stalled + 1 : 0
            lastFrame = frame
        }
    }

    private func poll() async { try? await Task.sleep(for: Self.histogramPeriod) }
}
