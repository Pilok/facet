import FacetHardware
import Foundation
import Testing
@testable import Facet

/// Never reaches the camera: the wait comes before the first request to it.
@MainActor
@Test func aCameraJustPluggedInIsNotOpenedWhileItBoots() async throws {
    let preview = PreviewModel(grabber: FrameGrabber(deviceName: "None"))
    preview.cameraPluggedIn()
    preview.setWanted(true)
    try await Task.sleep(for: .milliseconds(300))
    #expect(preview.state == .booting)

    preview.setWanted(false)
    try await Task.sleep(for: .milliseconds(300))
    #expect(preview.state == .off)
}
