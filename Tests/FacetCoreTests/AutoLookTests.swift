import Foundation
import Testing
@testable import FacetCore

/// The C1 as measured on a face in daylight (docs/uvc-control-map.md): brightness adds 1.35
/// luma levels per unit, white balance moves warmth by 1 (warm side) to 1.7 (cold side) per
/// 1000 K. The effect of exposure is given by the test.
private struct SimulatedCamera {
    var values: [ControlID: Int] = [.exposure: 10, .brightness: 110, .whiteBalance: 4314]
    var light = 1.0
    var lightWarmth = 0.0
    /// One EV per step, seen through a display gamma.
    var face: (Int) -> Double = { 121 * pow(1.37, Double(10 - $0)) }

    var look: Look {
        let luma = face(values[.exposure]!) * light + 1.35 * Double(values[.brightness]! - 110)
        let kelvin = Double(values[.whiteBalance]! - 4314) / 1000
        return Look(luma: min(255, max(0, luma)), warmth: 0.07 + lightWarmth + kelvin * (kelvin > 0 ? 1 : 1.7))
    }

    /// Runs the loop and returns every change written.
    mutating func run(_ auto: inout AutoLook, steps: Int, noise: Double = 0) -> [[ControlID: Int]] {
        var writes: [[ControlID: Int]] = []
        for i in 0..<steps {
            let wobble = i.isMultiple(of: 2) ? noise : -noise
            let seen = Look(luma: look.luma + wobble, warmth: look.warmth + wobble / 100)
            let change = auto.correction(for: seen, current: values)
            if !change.isEmpty { writes.append(change); values.merge(change) { $1 } }
        }
        return writes
    }
}

private let day = Preset(name: "Day", values: [.exposure: 10, .brightness: 110, .whiteBalance: 4314])
private func makeAuto() -> AutoLook { AutoLook(target: Look(luma: 121, warmth: 0.07), base: day, profile: .opalC1) }

@Test func autoLeavesAGoodImageAloneDespiteNoise() {
    var camera = SimulatedCamera(), auto = makeAuto()
    #expect(camera.run(&auto, steps: 30, noise: 5).isEmpty)
}

@Test func autoFollowsASmallLightDropWithBrightnessOnly() {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.light = 0.75
    _ = camera.run(&auto, steps: 8)
    #expect(abs(camera.look.luma - 121) <= 8)
    #expect(camera.values[.exposure] == 10)
}

@Test func autoUsesExposureWhenTheLightDropsALot() {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.light = 0.35
    _ = camera.run(&auto, steps: 30)
    #expect(abs(camera.look.luma - 121) <= 8)
    #expect(camera.values[.exposure]! < 10)
}

@Test func autoComesBackWhenTheLightReturns() {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.light = 0.35
    _ = camera.run(&auto, steps: 30)
    camera.light = 1
    _ = camera.run(&auto, steps: 30)
    #expect(abs(camera.look.luma - 121) <= 8)
}

/// Measured in daylight: raw 10 gives 121 but raw 9 already gives 240. When no setting
/// reaches the target, the loop must settle instead of flashing between the two.
@Test func autoDoesNotFlashAcrossTheExposureJump() {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.face = { $0 <= 9 ? 240 : 121 - 19 * Double($0 - 10) }
    camera.light = 0.4
    let writes = camera.run(&auto, steps: 60)
    #expect(writes.filter { $0[.exposure] != nil }.count <= 2)
    #expect(camera.run(&auto, steps: 20).isEmpty)
}

@Test(arguments: [-0.8, 0.8]) func autoBringsBackTheWarmth(shift: Double) {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.lightWarmth = shift
    _ = camera.run(&auto, steps: 20)
    #expect(abs(camera.look.warmth - 0.07) <= 0.12)
}

/// A clipped or very dark face has no usable colour: luma first.
@Test func autoFixesLumaBeforeWarmth() {
    var auto = makeAuto()
    let change = auto.correction(for: Look(luma: 240, warmth: 1), current: day.values)
    #expect(change[.whiteBalance] == nil)
    #expect(!change.isEmpty)
}

@Test(arguments: [0.0, 0.02, 20.0]) func autoStaysInsideTheRanges(light: Double) {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.light = light
    camera.lightWarmth = light > 1 ? 9 : -9
    _ = camera.run(&auto, steps: 80)
    for (id, value) in camera.values { #expect(DeviceProfile.opalC1.spec(id)!.range.contains(value)) }
}

/// Lamp, daylight, lamp again: a step that worked the first time must work the second time.
@Test(arguments: [0.30, 0.35]) func autoWorksAgainWhenTheSameLightComesBack(lamp: Double) {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.face = { $0 <= 9 ? 240 : 121 - 19 * Double($0 - 10) } // the jump measured on the C1
    for light in [lamp, 1, lamp, 1, lamp] {
        camera.light = light
        _ = camera.run(&auto, steps: 60)
        #expect(abs(camera.look.luma - 121) <= 12)
    }
}

/// Too dark for the target, but the colour can still be put right.
@Test func autoCorrectsWarmthWhenLumaIsOutOfReach() {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.face = { _ in 40 }
    camera.lightWarmth = 0.6
    _ = camera.run(&auto, steps: 60)
    #expect(abs(camera.look.warmth - 0.07) <= 0.15)
}

@Test func autoLeavesTheColourOfAClippedFaceAlone() {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.light = 20
    camera.lightWarmth = 0.6
    _ = camera.run(&auto, steps: 80)
    #expect(camera.values[.whiteBalance] == 4314)
}

/// An exposure step is offset by brightness, so the face does not drop before it climbs.
@Test(arguments: [0.2, 0.3]) func autoCrossesAnExposureStepWithoutAJump(light: Double) {
    var camera = SimulatedCamera(), auto = makeAuto()
    camera.light = light
    var seen = [camera.look.luma]
    for _ in 0..<80 {
        camera.values.merge(auto.correction(for: camera.look, current: camera.values)) { $1 }
        seen.append(camera.look.luma)
    }
    #expect(camera.values[.exposure]! < 10)
    #expect(zip(seen, seen.dropFirst()).allSatisfy { abs($0 - $1) <= 15 })
    #expect(abs(seen.last! - 121) <= 12)
}

/// Whatever the light, on both an even and the measured camera, a noisy face ends up still.
@Test(arguments: [true, false]) func autoSettlesInAnyLight(even: Bool) {
    for percent in stride(from: 2, through: 300, by: 2) {
        var camera = SimulatedCamera(), auto = makeAuto()
        if !even { camera.face = { $0 <= 9 ? 240 : 121 - 19 * Double($0 - 10) } }
        camera.light = Double(percent) / 100
        _ = camera.run(&auto, steps: 200, noise: 4)
        let late = camera.run(&auto, steps: 60, noise: 4)
        #expect(late.filter { $0[.exposure] != nil }.isEmpty, "light \(percent) %")
        #expect(late.count <= 6, "light \(percent) %: \(late.count) writes")
    }
}
