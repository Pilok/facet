import Foundation
import Testing
@testable import FacetCore

private actor Calls {
    var presets: [String] = []
    func record(_ name: String) { presets.append(name) }
}

@Test func schedulerCoalescesRapidRequests() async throws {
    let calls = Calls()
    let scheduler = ApplyScheduler(settle: .milliseconds(100)) { preset in
        await calls.record(preset.name)
        return .ok
    }
    async let first = scheduler.request({ Preset(name: "1", values: [:]) })
    try await Task.sleep(for: .milliseconds(10))
    async let second = scheduler.request({ Preset(name: "2", values: [:]) })
    try await Task.sleep(for: .milliseconds(10))
    async let third = scheduler.request({ Preset(name: "3", values: [:]) })

    let results = await [first, second, third]
    #expect(results == [nil, nil, .ok])
    #expect(await calls.presets == ["3"])
}

@Test func schedulerAppliesSpacedRequestsInOrder() async throws {
    let calls = Calls()
    let scheduler = ApplyScheduler(settle: .milliseconds(20)) { preset in
        await calls.record(preset.name)
        return .ok
    }
    #expect(await scheduler.request({ Preset(name: "a", values: [:]) }) == .ok)
    #expect(await scheduler.request({ Preset(name: "b", values: [:]) }) == .ok)
    #expect(await calls.presets == ["a", "b"])
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var _name: String
    init(_ name: String) { _name = name }
    var name: String { get { lock.withLock { _name } } set { lock.withLock { _name = newValue } } }
}

@Test func presetChangeSupersedesPendingArrival() async throws {
    let calls = Calls()
    let scheduler = ApplyScheduler(settle: .milliseconds(100)) { preset in
        await calls.record(preset.name); return .ok
    }
    async let arrival = scheduler.request({ Preset(name: "A", values: [:]) })
    try await Task.sleep(for: .milliseconds(10))
    async let change = scheduler.request({ Preset(name: "B", values: [:]) }, settle: .zero)
    #expect(await [arrival, change] == [nil, .ok])
    #expect(await calls.presets == ["B"])
}

@Test func presetIsReadAtApplyTime() async throws {
    let calls = Calls()
    let box = Box("before")
    let scheduler = ApplyScheduler(settle: .milliseconds(60)) { preset in
        await calls.record(preset.name); return .ok
    }
    async let outcome = scheduler.request({ Preset(name: box.name, values: [:]) })
    try await Task.sleep(for: .milliseconds(10))
    box.name = "after"
    #expect(await outcome == .ok)
    #expect(await calls.presets == ["after"])
}

private actor Timeline {
    var events: [String] = []
    func add(_ e: String) { events.append(e) }
}

@Test func exclusiveWorkNeverOverlapsAnApply() async throws {
    let timeline = Timeline()
    let scheduler = ApplyScheduler(settle: .zero) { _ in
        await timeline.add("apply-start")
        try? await Task.sleep(for: .milliseconds(50))
        await timeline.add("apply-end")
        return .ok
    }
    async let apply = scheduler.request({ Preset(name: "A", values: [:]) })
    try await Task.sleep(for: .milliseconds(10))
    let value = try await scheduler.exclusive {
        await timeline.add("exclusive")
        return 7
    }
    _ = await apply
    #expect(value == 7)
    #expect(await timeline.events == ["apply-start", "apply-end", "exclusive"])
}

private actor Outcomes {
    var all: [ApplyOutcome] = []
    func add(_ o: ApplyOutcome) { all.append(o) }
}

/// Measured on the C1: it accepts writes milliseconds after plug-in, then finishes booting
/// and puts its image controls back to factory values within the next second.
@Test func arrivalSurvivesACameraThatResetsItselfAfterTheFirstApply() async throws {
    let camera = Box("factory")
    let scheduler = ApplyScheduler(settle: .zero) { preset in camera.name = preset.name; return .ok }
    let outcomes = Outcomes()
    async let done: Void = scheduler.arrival({ Preset(name: "mine", values: [:]) }, confirmAfter: .milliseconds(80)) { await outcomes.add($0) }
    try await Task.sleep(for: .milliseconds(30))
    #expect(camera.name == "mine")
    camera.name = "factory"
    await done
    #expect(camera.name == "mine")
    #expect(await outcomes.all == [.ok, .ok])
}

@Test func newerChoiceCancelsTheArrivalConfirmation() async throws {
    let calls = Calls()
    let scheduler = ApplyScheduler(settle: .zero) { preset in await calls.record(preset.name); return .ok }
    async let done: Void = scheduler.arrival({ Preset(name: "A", values: [:]) }, confirmAfter: .milliseconds(300)) { _ in }
    while await calls.presets.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
    _ = await scheduler.request({ Preset(name: "B", values: [:]) }, settle: .zero)
    await done
    #expect(await calls.presets == ["A", "B"])
}

/// The first apply takes about a second on the C1: a preset chosen meanwhile is the latest
/// request, so the arrival stops there and the choice keeps its follow-up and its confirmation.
@Test func choiceDuringTheFirstApplyReplacesTheArrival() async throws {
    let timeline = Timeline()
    let scheduler = ApplyScheduler(settle: .zero) { preset in
        await timeline.add(preset.name)
        try? await Task.sleep(for: .milliseconds(50))
        return .ok
    }
    async let arrival: Void = scheduler.arrival({ Preset(name: "A", values: [:]) }, confirmAfter: .milliseconds(300)) { _ in }
    while await timeline.events.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
    await scheduler.change({ Preset(name: "B", values: [:]) }, confirmAfter: .milliseconds(300), report: { _ in }, followUp: { await timeline.add("follow-up") })
    await arrival
    #expect(await timeline.events == ["A", "B", "follow-up", "B"])
}

/// Choosing a preset right after plug-in must not lose the confirmation: the camera is
/// still about to reset itself.
@Test func changeDuringBootIsConfirmed() async throws {
    let camera = Box("factory")
    let scheduler = ApplyScheduler(settle: .milliseconds(20)) { preset in camera.name = preset.name; return .ok }
    async let arrival: Void = scheduler.arrival({ Preset(name: "A", values: [:]) }, confirmAfter: .milliseconds(80)) { _ in }
    try await Task.sleep(for: .milliseconds(5))
    async let change: Void = scheduler.change({ Preset(name: "B", values: [:]) }, confirmAfter: .milliseconds(80), report: { _ in }, followUp: {})
    try await Task.sleep(for: .milliseconds(20))
    #expect(camera.name == "B")
    camera.name = "factory"
    _ = await (arrival, change)
    #expect(camera.name == "B")
}

@Test func changeOutsideBootAppliesOnce() async throws {
    let calls = Calls()
    let scheduler = ApplyScheduler(settle: .zero) { preset in await calls.record(preset.name); return .ok }
    await scheduler.change({ Preset(name: "B", values: [:]) }, confirmAfter: .milliseconds(40), report: { _ in }, followUp: {})
    try await Task.sleep(for: .milliseconds(80))
    #expect(await calls.presets == ["B"])
}

@Test func onlyTheLatestChangeRunsItsFollowUp() async throws {
    let timeline = Timeline()
    let scheduler = ApplyScheduler(settle: .zero) { _ in
        try? await Task.sleep(for: .milliseconds(20))
        return .ok
    }
    await withTaskGroup(of: Void.self) { group in
        for name in ["1", "2", "3"] {
            group.addTask {
                await scheduler.change({ Preset(name: name, values: [:]) }, confirmAfter: .zero, report: { _ in }, followUp: { await timeline.add(name) })
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
    #expect(await timeline.events == ["3"])
}

@Test func followUpIsSkippedOnlyWhenTheCameraIsGone() async {
    for (outcome, expected) in [(ApplyOutcome.ok, 1), (.mismatched([.contrast]), 1), (.disconnected, 0)] {
        let timeline = Timeline()
        let scheduler = ApplyScheduler(settle: .zero) { _ in outcome }
        await scheduler.change({ Preset(name: "A", values: [:]) }, confirmAfter: .zero, report: { _ in }, followUp: { await timeline.add("run") })
        #expect(await timeline.events.count == expected)
    }
}

/// Quitting waits for the queue: work queued during the apply must run after the follow-up,
/// or the app would quit with the lens blurred.
@Test func followUpRunsBeforeWorkQueuedDuringTheApply() async throws {
    actor Log { var lines: [String] = []; func add(_ s: String) { lines.append(s) } }
    let log = Log()
    let scheduler = ApplyScheduler(settle: .zero) { _ in
        await log.add("apply"); try? await Task.sleep(for: .milliseconds(80)); return .ok
    }
    async let change: Void = scheduler.change({ Preset(name: "P", values: [:]) }, confirmAfter: .zero, report: { _ in }) {
        await log.add("follow-up")
    }
    try await Task.sleep(for: .milliseconds(30))
    try await scheduler.exclusive { await log.add("quit") }
    await change
    #expect(await log.lines == ["apply", "follow-up", "quit"])
}

/// Dragging a scale asks for dozens of writes. Behind a camera that hangs, each would wait for its own timeout.
@Test func aDragLeavesOneWriteWaitingWithTheLastValue() async throws {
    let calls = Calls()
    let box = Box("0")
    let scheduler = ApplyScheduler(settle: .zero) { _ in .ok }
    async let slow: Void = scheduler.exclusive { try await Task.sleep(for: .milliseconds(80)) }
    try await Task.sleep(for: .milliseconds(20))
    let drag = (1...20).map { step in
        box.name = "\(step)"
        return Task { try await scheduler.latest(.brightness) { await calls.record(box.name) } }
    }
    async let other = scheduler.latest(.contrast) { await calls.record("contrast") }
    var written = 0
    for task in drag where try await task.value { written += 1 }
    #expect(try await other)
    try await slow
    #expect(written == 1)
    #expect(await calls.presets.sorted() == ["20", "contrast"])

    #expect(try await scheduler.latest(.brightness) { await calls.record("after") })
    #expect(await calls.presets.last == "after")
}

@Test func aFailedWriteDoesNotBlockTheNextOne() async throws {
    let scheduler = ApplyScheduler(settle: .zero) { _ in .ok }
    await #expect(throws: UVCError.disconnected) { try await scheduler.latest(.brightness) { throw UVCError.disconnected } }
    #expect(try await scheduler.latest(.brightness) {})
}
