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
    async let first = scheduler.request(Preset(name: "1", values: [:]))
    try await Task.sleep(for: .milliseconds(10))
    async let second = scheduler.request(Preset(name: "2", values: [:]))
    try await Task.sleep(for: .milliseconds(10))
    async let third = scheduler.request(Preset(name: "3", values: [:]))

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
    #expect(await scheduler.request(Preset(name: "a", values: [:])) == .ok)
    #expect(await scheduler.request(Preset(name: "b", values: [:])) == .ok)
    #expect(await calls.presets == ["a", "b"])
}
