import FacetCore
import FacetHardware
import Foundation

/// Runs the camera while the menu is open and the C1 is connected, and publishes the histogram.
/// Separate from `AppModel` so that ten updates a second redraw only the preview.
@MainActor
final class PreviewModel: ObservableObject {
    enum State: Equatable { case off, starting, live, denied, busy }

    /// Right after a plug-in the camera answers on USB before macOS lists it as a video device.
    nonisolated static let retryDelay: Duration = .milliseconds(500)
    nonisolated static let histogramPeriod: Duration = .milliseconds(100)

    @Published private(set) var state: State = .off
    @Published private(set) var histogram: ImageHistogram?

    let grabber: FrameGrabber
    private var wanted = false
    private var worker: Task<Void, Never>?

    init(grabber: FrameGrabber) { self.grabber = grabber }

    func setWanted(_ wanted: Bool) {
        guard wanted != self.wanted else { return }
        self.wanted = wanted
        if worker == nil { worker = Task { await run(); worker = nil } }
    }

    /// One loop owns the camera: opening and closing never overlap, whatever the menu does.
    private func run() async {
        while wanted {
            state = .starting
            do {
                try await grabber.start()
            } catch RefocusError.disconnected {
                try? await Task.sleep(for: Self.retryDelay)
                continue
            } catch {
                state = error as? RefocusError == .permissionDenied ? .denied : .busy
                // Shown until the menu closes; the next opening tries again.
                while wanted { try? await Task.sleep(for: Self.histogramPeriod) }
                continue
            }
            state = .live
            while wanted {
                histogram = grabber.histogram
                try? await Task.sleep(for: Self.histogramPeriod)
            }
            state = .off
            histogram = nil
            await grabber.stop()
        }
        state = .off
    }
}
