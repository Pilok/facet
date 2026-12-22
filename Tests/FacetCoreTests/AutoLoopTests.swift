import Testing
@testable import FacetCore

/// A room with a face, a menu and perhaps another app using the camera. Sleeping moves its clock;
/// the loop is stopped after `lifetime` seconds.
private actor Room: AutoCamera {
    var values: [ControlID: Int] = [.exposure: 10, .brightness: 110, .whiteBalance: 4314]
    var clock = 0.0
    let lifetime: Double
    var light: Double
    var face: Bool
    var menuUntil: Double
    var callUntil: Double
    var refusesToOpen: Bool

    private(set) var opened: [Double] = []
    private(set) var closed: [Double] = []
    private(set) var writes: [(time: Double, change: [ControlID: Int])] = []
    private(set) var isOpen = false
    private var closedAt = -100.0

    init(light: Double = 0.75, face: Bool = true, menuUntil: Double = 0, callUntil: Double = 0,
         refusesToOpen: Bool = false, lifetime: Double = 100) {
        self.light = light; self.face = face; self.menuUntil = menuUntil
        self.callUntil = callUntil; self.refusesToOpen = refusesToOpen; self.lifetime = lifetime
    }

    var luma: Double { 121 * light + 1.35 * Double(values[.brightness]! - 110) }

    func menuIsOpen() -> Bool { clock < menuUntil }
    func timeSinceOwnStream() -> Duration? { isOpen || menuIsOpen() ? nil : .seconds(clock - max(closedAt, menuUntil > 0 ? menuUntil : -100)) }
    /// Like macOS: also true for Facet's own stream, and for about 2 s after it stops.
    func cameraIsRunning() -> Bool {
        clock < callUntil || isOpen || menuIsOpen() || clock - closedAt < 2 || (menuUntil > 0 && clock - menuUntil < 2)
    }
    func open() throws {
        if refusesToOpen { throw UVCError.disconnected }
        isOpen = true; opened.append(clock)
    }
    func close() { isOpen = false; closedAt = clock; closed.append(clock) }
    func look() -> Look? { face ? Look(luma: luma, warmth: 0.07) : nil }
    func currentValues() -> [ControlID: Int] { values }
    func write(_ change: [ControlID: Int]) { values.merge(change) { $1 }; writes.append((clock, change)) }
    func sleep(_ duration: Duration) throws {
        clock += Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        if clock > lifetime { throw CancellationError() }
    }
}

private func run(_ room: Room) async {
    let day = Preset(name: "Day", values: [.exposure: 10, .brightness: 110, .whiteBalance: 4314])
    await AutoLoop.run(AutoLook(target: Look(luma: 121, warmth: 0.07), base: day, profile: .opalC1), on: room)
}

/// The camera light must never come on by itself.
@Test func autoNeverOpensTheCameraWhenNobodyUsesIt() async {
    let room = Room()
    await run(room)
    #expect(await room.opened.isEmpty)
}

@Test func autoCorrectsWhileTheMenuIsOpen() async {
    let room = Room(menuUntil: 100)
    await run(room)
    #expect(abs(await room.luma - 121) <= 12)
}

@Test func autoCorrectsDuringACallThenReleasesTheCamera() async {
    let room = Room(callUntil: 100)
    await run(room)
    #expect(abs(await room.luma - 121) <= 12)
    #expect(await room.isOpen == false)
    #expect((2...5).contains(await room.opened.count))
}

/// macOS reports Facet's own stream too: read too early, it would keep the camera on for ever.
@Test func autoStopsUsingTheCameraAfterTheCall() async {
    let room = Room(light: 1, callUntil: 20, lifetime: 300)
    await run(room)
    #expect(await room.opened.allSatisfy { $0 < 20 })
}

@Test func autoLetsGoWhenTheMenuCloses() async {
    let room = Room(menuUntil: 10, lifetime: 120)
    await run(room)
    #expect(await room.opened.allSatisfy { $0 < 10 })
}

/// A menu closed in the middle of a correction turns the camera off at once.
@Test func autoStopsMidCorrectionWhenTheMenuCloses() async {
    let room = Room(light: 0.3, menuUntil: 2, lifetime: 60)
    await run(room)
    #expect(await room.writes.allSatisfy { $0.time <= 2.5 })
}

@Test func autoWritesNothingWithoutAFace() async {
    let room = Room(face: false, callUntil: 100)
    await run(room)
    #expect(await room.writes.isEmpty)
    #expect(await room.isOpen == false)
}

@Test func autoSurvivesACameraThatRefusesToOpen() async {
    let room = Room(menuUntil: 100, refusesToOpen: true)
    await run(room)
    #expect(await room.writes.isEmpty)
}

/// In a call every change shows: small steps, well apart.
@Test func autoMovesInSmallSteps() async {
    let room = Room(callUntil: 100)
    await run(room)
    let brightness = await room.writes.compactMap { $0.change[.brightness] }
    #expect(zip([110] + brightness, brightness).allSatisfy { abs($0 - $1) <= 5 })
    #expect(!brightness.isEmpty)
}

@Test func leaseTellsHowLongTheCameraHasBeenOff() async throws {
    let lease = CameraLease(open: {}, close: {})
    #expect(await lease.idleTime! > .seconds(3600))
    try await lease.acquire()
    try await lease.acquire()
    await lease.release()
    #expect(await lease.idleTime == nil)
    await lease.release()
    #expect(await lease.idleTime! < .seconds(5))
}

/// Hanging up during a large correction: the camera light goes off within seconds.
@Test func autoReleasesTheCameraSoonAfterTheCallEnds() async {
    let room = Room(light: 0.3, callUntil: 1, lifetime: 100)
    await run(room)
    #expect(await room.closed.last! <= 9)
}

/// A correction cut by that limit goes on after a short pause, not 30 s later.
@Test func autoFinishesALargeCorrectionSoon() async {
    let room = Room(light: 0.55, callUntil: 100, lifetime: 40)
    await run(room)
    #expect(await room.opened.count >= 2)
    #expect(abs(await room.luma - 121) <= 12)
}
