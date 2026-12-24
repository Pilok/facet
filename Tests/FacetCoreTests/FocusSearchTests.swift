import Foundation
import Testing
@testable import FacetCore

private actor Counter {
    var n = 0
    func next() -> Int { n += 1; return n }
}

private struct Busy: Error {}
private let lens = 0...255

@Test func coarsePositionsCoverFullRange() {
    #expect(FocusSearch.coarsePositions(in: lens) == Array(stride(from: 0, through: 240, by: 16)) + [255])
}

@Test func finePositionsAreClamped() {
    #expect(FocusSearch.finePositions(around: 250, in: lens) == [234, 238, 242, 246, 250, 254, 255])
    #expect(FocusSearch.finePositions(around: 0, in: lens) == [0, 4, 8, 12, 16])
}

@Test func findsPeakOfSyntheticCurve() async throws {
    let best = try await FocusSearch.run(in: lens) { x in Double(500 - abs(x - 151)) }
    #expect(abs(best - 151) <= 4)
}

@Test func measuresEachPositionOnce() async throws {
    let seen = PositionLog()
    _ = try await FocusSearch.run(in: lens) { x in await seen.add(x); return Double(500 - abs(x - 151)) }
    let positions = await seen.positions
    #expect(positions.count == Set(positions).count)
    #expect(positions.count <= 17 + 8)
}

private actor PositionLog {
    var positions: [Int] = []
    func add(_ x: Int) { positions.append(x) }
}

@Test func propagatesDisconnect() async {
    let counter = Counter()
    await #expect(throws: UVCError.disconnected) {
        _ = try await FocusSearch.run(in: lens) { x in
            if await counter.next() == 3 { throw UVCError.disconnected }
            return Double(x)
        }
    }
}

// FocusController: the device-facing wrapper Refocuser builds on.

@Test func refocusWritesBestValueLast() async throws {
    let device = FakeDevice(initial: [.focus: 146])
    let best = try await FocusController.refocus(device: device, profile: .opalC1, settle: .zero) {
        Double(500 - abs(device.value(.focus)! - 160))
    }
    #expect(abs(best - 160) <= 4)
    #expect(device.writes.last?.value == best)
    #expect(device.value(.focus) == best)
    #expect(device.writes.allSatisfy { [.focus, .focusAuto].contains($0.spec.id) })
}

@Test func refocusRestoresStartingFocusOnFailure() async {
    let device = FakeDevice(initial: [.focus: 146])
    let counter = Counter()
    await #expect(throws: Busy.self) {
        _ = try await FocusController.refocus(device: device, profile: .opalC1, settle: .zero) {
            if await counter.next() == 5 { throw Busy() }
            return 1
        }
    }
    #expect(device.writes.count > 1)
    #expect(device.writes.last?.value == 146)
    #expect(device.value(.focus) == 146)
}

@Test func refocusReportsDisconnect() async {
    let device = FakeDevice(disconnectAfterWrites: 3, initial: [.focus: 146])
    await #expect(throws: UVCError.disconnected) {
        _ = try await FocusController.refocus(device: device, profile: .opalC1, settle: .zero) { 1 }
    }
}

@Test func refocusSwitchesFocusAutoOffFirst() async throws {
    let device = FakeDevice(initial: [.focus: 130, .focusAuto: 1], lockedWhileAuto: [.focus: .focusAuto])
    let best = try await FocusController.refocus(device: device, profile: .opalC1, settle: .zero) {
        Double(500 - abs(device.value(.focus)! - 200))
    }
    #expect(abs(best - 200) <= 4)
    #expect(device.writes.first?.spec.id == .focusAuto)
    #expect(device.value(.focusAuto) == 0)
}

@Test func flatSceneIsRefused() async {
    await #expect(throws: FocusSearchError.noContrast) {
        _ = try await FocusSearch.run(in: lens) { _ in 42 }
    }
    await #expect(throws: FocusSearchError.noContrast) {
        _ = try await FocusSearch.run(in: lens) { x in 100 + Double(x % 3) }
    }
}

@Test func flatSceneRestoresStartingFocus() async {
    let device = FakeDevice(initial: [.focus: 146])
    await #expect(throws: FocusSearchError.noContrast) {
        _ = try await FocusController.refocus(device: device, profile: .opalC1, settle: .zero) { 0 }
    }
    #expect(device.value(.focus) == 146)
}

/// Measured on the C1 with the lens covered: scores are sensor noise close to 0, so their
/// relative spread is large although there is nothing to focus on.
@Test func coveredLensIsRefusedDespiteLargeRelativeSpread() async {
    await #expect(throws: FocusSearchError.noContrast) {
        _ = try await FocusSearch.run(in: lens) { x in x == 16 ? 0.04 : 0.01 }
    }
}

/// Measured on the C1 facing a person: about 445 in focus, 25 to 52 out of focus.
@Test func realSceneIsAccepted() async throws {
    let best = try await FocusSearch.run(in: lens) { x in 25 + 420 * exp(-pow(Double(x - 144) / 30, 2)) }
    #expect(best == 144)
}

/// The C1 raises any focus below 110 to 110: sweeping there measures the same position again.
@Test func refocusStaysInsideTheProfileRange() async throws {
    let device = FakeDevice(initial: [.focus: 146])
    let best = try await FocusController.refocus(device: device, profile: .opalC1, settle: .zero) {
        Double(500 - abs(device.value(.focus)! - 110))
    }
    let written = device.writes.filter { $0.spec.id == .focus }.map(\.value)
    #expect(best == 110)
    #expect(written.allSatisfy { (110...255).contains($0) })
    #expect(written.contains(255))
}

// Restarting the camera's own autofocus. Measured on the C1: switching it off and on does
// nothing while the image is roughly sharp; from a blurred image it converges in 0.3 s.

@Test func restartAutofocusBlursThenHandsBack() async throws {
    let device = FakeDevice(initial: [.focus: 146, .focusAuto: 1], lockedWhileAuto: [.focus: .focusAuto])
    try await FocusController.restartAutofocus(device: device, profile: .opalC1, settle: .zero)
    #expect(device.writes.map(\.spec.id) == [.focusAuto, .focus, .focusAuto])
    #expect(device.writes.map(\.value) == [0, 110, 1])
}

@Test func restartAutofocusNeverLeavesItOff() async {
    let device = FakeDevice(failWritesFor: [.focus], initial: [.focusAuto: 1])
    await #expect(throws: (any Error).self) {
        try await FocusController.restartAutofocus(device: device, profile: .opalC1, settle: .zero)
    }
    #expect(device.value(.focusAuto) == 1)
}

@Test func restartAutofocusRetriesALostHandBack() async throws {
    let device = FakeDevice(dropWrites: [3], initial: [.focus: 146, .focusAuto: 1])
    try await FocusController.restartAutofocus(device: device, profile: .opalC1, settle: .zero)
    #expect(device.value(.focusAuto) == 1)
}

@Test func restartAutofocusReportsAHandBackThatNeverSticks() async {
    let device = FakeDevice(dropWrites: [3, 4], initial: [.focus: 146, .focusAuto: 1])
    await #expect(throws: (any Error).self) {
        try await FocusController.restartAutofocus(device: device, profile: .opalC1, settle: .zero)
    }
}
