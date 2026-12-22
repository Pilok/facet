import FacetCore
import FacetHardware
import Foundation

/// The real camera, menu and clock behind `AutoLoop`. One per run: once the user leaves
/// auto mode, writes of an old run are refused by the model.
struct AutoPilot: AutoCamera {
    let model: AppModel
    let grabber: FrameGrabber
    let deviceName: String
    let run: Int

    func menuIsOpen() async -> Bool { await model.menuVisible }
    func timeSinceOwnStream() async -> Duration? { await grabber.idleTime }
    func cameraIsRunning() async -> Bool { CameraActivity.isRunning(deviceNamed: deviceName) }
    func open() async throws { try await grabber.start() }
    func close() async { await grabber.stop() }
    func currentValues() async -> [ControlID: Int] { await model.working.values }
    func write(_ change: [ControlID: Int]) async throws { try await model.writeAuto(change, run: run) }
    func sleep(_ duration: Duration) async throws { try await Task.sleep(for: duration) }

    func look() async throws -> Look? {
        let look = try await grabber.faceLook()
        await model.logAuto(look.map { String(format: "look luma=%.0f warmth=%+.2f", $0.luma, $0.warmth) } ?? "no face")
        return look
    }
}
