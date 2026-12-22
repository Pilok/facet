import Testing
@testable import FacetCore

private func peak(_ bins: [Int]) -> Int? { bins.firstIndex(of: bins.max()!) }

@Test func histogramPutsNeutralGreyInTheSameBinEverywhere() {
    var h = ImageHistogram()
    h.add(y: 128, cb: 128, cr: 128)
    #expect([h.luma, h.red, h.green, h.blue].allSatisfy { peak($0) == 32 })
    #expect(h.luma.count == 64)
}

@Test func histogramKeepsBlackAndWhiteAtTheEnds() {
    var h = ImageHistogram()
    h.add(y: 0, cb: 128, cr: 128)
    h.add(y: 255, cb: 128, cr: 128)
    #expect(h.luma.first == 1)
    #expect(h.luma.last == 1)
    #expect(h.luma.reduce(0, +) == 2)
}

/// Pure red in full-range BT.709 is Y 54, Cb 99, Cr 255.
@Test func histogramSeparatesColours() {
    var h = ImageHistogram()
    h.add(y: 54, cb: 99, cr: 255)
    #expect(peak(h.red)! >= 62)
    #expect(peak(h.green)! <= 1)
    #expect(peak(h.blue)! <= 1)
}

/// One clipped end must not flatten the rest of the curve.
@Test func histogramScaleIgnoresTheClippedEnds() {
    var h = ImageHistogram()
    for _ in 0..<1000 { h.add(y: 255, cb: 128, cr: 128) }
    for _ in 0..<10 { h.add(y: 100, cb: 128, cr: 128) }
    #expect(h.displayPeak == 10)
}
