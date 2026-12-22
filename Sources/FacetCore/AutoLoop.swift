/// What the auto mode loop needs from the camera, the menu and the clock.
public protocol AutoCamera: Sendable {
    func menuIsOpen() async -> Bool
    /// Time since Facet last had the camera open, `nil` while it has it.
    func timeSinceOwnStream() async -> Duration?
    /// True when any app has the camera running, Facet included.
    func cameraIsRunning() async -> Bool
    func open() async throws
    func close() async
    /// How the face looks now, `nil` when there is none.
    func look() async throws -> Look?
    func currentValues() async -> [ControlID: Int]
    func write(_ change: [ControlID: Int]) async throws
    func sleep(_ duration: Duration) async throws
}

/// Keeps the face at the target while somebody is using the camera: the menu's preview or
/// another app. Never turns the camera on otherwise. In a call it corrects, lets the camera go,
/// and looks again later.
public enum AutoLoop {
    /// Between two measures. The C1 shows a new setting within 0.5 s.
    static let step: Duration = .milliseconds(600)
    /// Between two checks for an app that starts using the camera.
    static let idle: Duration = .seconds(2)
    /// Seconds between two looks during a call.
    static let rest = 30
    /// macOS still reports Facet's own stream for 1 to 2 s after it stops.
    static let ownStreamEcho: Duration = .seconds(3)
    private static let steadyMeasures = 3
    private static let missesAllowed = 5
    /// About 7 s. Facet cannot tell that a call has ended while it has the camera open itself,
    /// so a long correction lets go, checks, and goes on.
    private static let maxMeasures = 12

    /// Runs until the task is cancelled.
    public static func run(_ auto: AutoLook, on camera: some AutoCamera) async {
        var auto = auto
        do {
            while true {
                try Task.checkCancellation()
                if await camera.menuIsOpen() {
                    await round(&auto, on: camera, forMenu: true)
                    try await camera.sleep(step)
                } else if await isUsedByAnotherApp(camera) {
                    let settled = await round(&auto, on: camera, forMenu: false)
                    for _ in 0..<(settled ? rest : 0) where await !camera.menuIsOpen() { try await camera.sleep(.seconds(1)) }
                } else {
                    try await camera.sleep(idle)
                }
            }
        } catch {}
    }

    private static func isUsedByAnotherApp(_ camera: some AutoCamera) async -> Bool {
        guard let quiet = await camera.timeSinceOwnStream(), quiet >= ownStreamEcho else { return false }
        return await camera.cameraIsRunning()
    }

    /// Corrects until the look holds still, the face stays away, or the menu that asked for it closes.
    /// Returns false when it stopped in the middle of a correction.
    @discardableResult
    private static func round(_ auto: inout AutoLook, on camera: some AutoCamera, forMenu: Bool) async -> Bool {
        guard (try? await camera.open()) != nil else { return true }
        var steady = 0, misses = 0
        do {
            for _ in 0..<maxMeasures where steady < steadyMeasures && misses < missesAllowed {
                try Task.checkCancellation()
                if forMenu, await !camera.menuIsOpen() { break }
                if let look = try await camera.look() {
                    let change = auto.correction(for: look, current: await camera.currentValues())
                    if change.isEmpty { steady += 1 } else { steady = 0; try await camera.write(change) }
                } else {
                    misses += 1
                }
                try await camera.sleep(step)
            }
        } catch { steady = steadyMeasures } // A camera that fails is not asked again at once.
        await camera.close()
        return steady > 0 || misses >= missesAllowed
    }
}
