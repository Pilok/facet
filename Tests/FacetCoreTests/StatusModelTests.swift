import Testing
@testable import FacetCore

private func connected() -> StatusModel {
    var status = StatusModel()
    status.connectionChanged(true)
    return status
}

@Test func outcomeMapsToStatusWhenConnected() {
    var status = connected()
    status.applied(.ok); #expect(status.camera == .ok)
    status.applied(.mismatched([.focus])); #expect(status.camera == .mismatch)
    status.applied(.disconnected); #expect(status.camera == .notConnected)
}

@Test func lateOutcomeNeverReportsAnAbsentCameraAsWorking() {
    var status = connected()
    status.connectionChanged(false)
    status.applied(.ok); #expect(status.camera == .notConnected)
    status.applied(.mismatched([.focus])); #expect(status.camera == .notConnected)
}

@Test func applyOutcomeNeverEndsARefocus() {
    var status = connected()
    let started = status.refocusStarted()
    status.applied(.ok)
    let again = status.refocusStarted()
    #expect(started)
    #expect(status.isRefocusing)
    #expect(!again)
}

@Test func noticeSurvivesTheArrivalApply() {
    var status = StatusModel()
    status.post("Presets file was unreadable")
    status.connectionChanged(true)
    status.applied(.ok)
    #expect(status.notice == "Presets file was unreadable")
}

@Test func unplugEndsARefocus() {
    var status = connected()
    _ = status.refocusStarted()
    status.connectionChanged(false)
    #expect(!status.isRefocusing)
}
