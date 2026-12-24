import FacetCore
import IOKit
import Testing
@testable import FacetHardware

/// What the camera did not answer in time ends the work under way, like an unplug. A refusal does not.
@Test(arguments: [0xE000_4051, 0xE000_02D6, 0xE000_02ED, 0xE000_02C0, 0xE000_02EB] as [UInt32])
func noAnswerCountsAsDisconnected(code: UInt32) {
    #expect(IOKitUVCDevice.map(IOReturn(bitPattern: code)) == .disconnected)
}

@Test func aRefusedSettingIsNotADisconnection() {
    let stall = IOReturn(bitPattern: 0xE000_404F)
    #expect(IOKitUVCDevice.map(stall) == .requestFailed(stall))
}

/// The C1 answers in 1 to 2 ms. Two timeouts must fit in the 2 s Facet waits before quitting.
@Test func aRequestIsGivenUpWithinASecond() {
    #expect(1...1000 ~= IOKitUVCDevice.requestTimeout)
}
