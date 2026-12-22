import Testing
@testable import FacetCore

private let steps = [-100, -50, 0, 50, 100]

@Test func neutralToneChangesNothing() {
    let curve = ToneCurve(Tone())
    #expect(Tone().isNeutral)
    #expect(curve.luma == (0...255).map { UInt8($0) })
    for y in [0, 40, 200, 255] { #expect(curve.chroma(180, y: y) == 180) }
}

@Test func shadowsLiftTheDarkAndLeaveTheBright() {
    let curve = ToneCurve(Tone(shadows: 100))
    #expect(curve.luma[50] >= 80)
    #expect(abs(Int(curve.luma[220]) - 220) <= 3)
}

@Test func highlightsCalmTheBrightAndLeaveTheDark() {
    let curve = ToneCurve(Tone(highlights: -100))
    #expect(curve.luma[200] <= 170)
    #expect(abs(Int(curve.luma[35]) - 35) <= 3)
}

/// A brighter pixel must never end up darker than its neighbour, and black and white stay put.
@Test func everyToneKeepsTheOrderOfTheLevels() {
    for shadows in steps {
        for highlights in steps {
            let luma = ToneCurve(Tone(shadows: shadows, highlights: highlights)).luma
            #expect(luma.first == 0 && luma.last == 255)
            #expect(zip(luma, luma.dropFirst()).allSatisfy { $0 <= $1 }, "shadows \(shadows) highlights \(highlights)")
        }
    }
}

/// A lifted shadow keeps its colour instead of turning grey, within the limit that holds noise back.
@Test func colourFollowsTheLight() {
    let curve = ToneCurve(Tone(shadows: 100))
    let gain = Double(curve.luma[60]) / 60
    #expect(abs(Double(curve.chroma(148, y: 60)) - (128 + 20 * gain)) <= 1)
    #expect(curve.chroma(148, y: 2) <= 168)
    #expect(curve.chroma(255, y: 60) == 255)
    #expect(curve.chroma(0, y: 60) == 0)
}

@Test func toneStaysInItsRange() {
    #expect(Tone(shadows: 400, highlights: -400) == Tone(shadows: 100, highlights: -100))
}

/// Rounding towards grey would give dark areas a colour cast as soon as a slider moves.
@Test func faintColoursSurviveATinyChange() {
    let curve = ToneCurve(Tone(highlights: -100))
    #expect(curve.chroma(125, y: 20) == 125)
    #expect(curve.chroma(131, y: 20) == 131)
}
