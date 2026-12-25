import FacetCore
import Foundation
import Testing
@testable import Facet

private let controls = ControlDisplay.all(from: DeviceProfile.opalC1.controls)
private func control(_ id: ControlID) -> ControlDisplay { controls.first { $0.id == id }! }

// MARK: Scale

@Test func everyScaleReachesItsEndsAndItsMiddle() {
    for control in controls {
        let scale = ScaleGeometry(limits: control.limits, width: 340)
        #expect(scale.whole(scale.value(at: ScaleGeometry.inset)) == control.limits.lowerBound)
        #expect(scale.whole(scale.value(at: 340 - ScaleGeometry.inset)) == control.limits.upperBound)
        #expect(scale.whole(scale.value(at: -50)) == control.limits.lowerBound)
        #expect(scale.whole(scale.value(at: 900)) == control.limits.upperBound)
        for value in [control.limits.lowerBound, (control.limits.lowerBound + control.limits.upperBound) / 2, control.limits.upperBound] {
            #expect(scale.whole(scale.value(at: scale.x(of: Double(value)))) == value)
        }
    }
}

@Test func exposureHasOneDotPerStop() {
    let scale = ScaleGeometry(limits: control(.exposure).limits, width: 340)
    #expect(control(.exposure).limits == -9...9 && scale.intervals == 18)
    #expect((0...18).filter(scale.isMajor) == [0, 3, 6, 9, 12, 15, 18])
    #expect(scale.x(ofDot: 9) == 170 && scale.x(of: 0) == 170)
}

@Test func pressingTheThumbKeepsTheValue() {
    let scale = ScaleGeometry(limits: 0...255, width: 340)
    let thumb = scale.x(of: 150)
    #expect(scale.grab(at: thumb + 7.9, current: 150) == 150)
    #expect(scale.whole(scale.grab(at: thumb + 20, current: 150)) > 150)
}

@Test func shiftDividesTheSpeedByTen() {
    let scale = ScaleGeometry(limits: 2800...6500, width: 340)
    #expect(abs(scale.change(over: 326, fine: false) - 3700) < 0.001)
    #expect(abs(scale.change(over: 326, fine: true) - 370) < 0.001)
}

// MARK: Values

@Test func settingsKeepTheOrderOfTheDesign() {
    #expect(controls.map(\.id) == [.exposure, .brightness, .contrast, .whiteBalance, .saturation, .sharpness, .focus])
}

@Test func valuesShowTheirUnitAndSign() {
    #expect(control(.exposure).text(9) == "0 EV")
    #expect(control(.exposure).text(12) == "−3 EV")
    #expect(control(.exposure).text(6) == "+3 EV")
    #expect(control(.saturation).text(50) == "0")
    #expect(control(.saturation).text(45) == "−5")
    #expect(control(.saturation).text(62) == "+12")
    #expect(control(.whiteBalance).text(4300) == "4300 K")
    #expect(control(.brightness).text(110) == "110")
}

@Test func shownValuesGoBackToTheSameRawValue() {
    for control in controls {
        for raw in control.spec.range { #expect(control.raw(control.shown(raw)) == raw) }
    }
}

// MARK: Histogram

@Test(arguments: [(nil, false), (0, false), (0.0099, false), (0.01, true), (0.1, true), (0.4, true)] as [(Double?, Bool)])
func endsLightUpFromOnePercent(share: Double?, alert: Bool) { #expect(HistogramButton.isAlert(share) == alert) }

@Test func markersAreFullAtTenPercent() {
    #expect(HistogramButton.fill(0.05) == 0.5)
    #expect(HistogramButton.fill(0.1) == 1 && HistogramButton.fill(0.4) == 1)
    #expect(HistogramButton.fill(0.01) == 0.15)
}

/// Down, not to the nearest: "1 %" is written from the share that lights the end up.
@Test(arguments: [(0, "0"), (0.0099, "0"), (0.01, "1"), (0.0199, "1"), (0.07, "7"), (0.29, "29"), (0.57, "57"), (1, "100")] as [(Double, String)])
func sharesAreWholePercents(share: Double, digits: String) {
    #expect(HistogramButton.text(share).filter(\.isNumber) == digits)
}

// MARK: Texts

@MainActor @Test func theMenuNeverReopensOnTheAboutPage() {
    let layout = MenuLayout()
    layout.showsAbout = true
    layout.toggleList()
    layout.menuClosed()
    #expect(!layout.showsAbout && layout.showsList)
}

@Test func bothLanguagesHaveTheSameTexts() throws {
    func texts(_ language: String) throws -> [String: String] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/Facet/Resources/\(language).lproj/Localizable.strings")
        return try #require(NSDictionary(contentsOf: file) as? [String: String])
    }
    let english = try texts("en"), french = try texts("fr")
    #expect(Set(english.keys) == Set(french.keys))
    #expect(english.allSatisfy { $0 == $1 })
    #expect(french.values.allSatisfy { !$0.isEmpty })
}
