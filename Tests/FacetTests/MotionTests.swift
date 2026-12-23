import Foundation
import Testing
@testable import Facet

/// The design's own table of the two moves: values every 5 ms, in points.
private struct Sample: CustomTestStringConvertible {
    let part, way: String
    let numbers: [Double?]
    var testDescription: String { "\(part) \(way) \(numbers[0]!) ms" }

    static let all: [Sample] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("motion.csv")
        return try! String(contentsOf: file, encoding: .utf8).split(separator: "\n").dropFirst().map { line in
            let cells = line.split(separator: ",", omittingEmptySubsequences: false)
            return Sample(part: String(cells[0]), way: String(cells[1]), numbers: cells.dropFirst(2).map { Double($0) })
        }
    }()
}

private func isClose(_ a: Double, _ b: Double, _ tolerance: Double) -> Bool { abs(a - b) <= tolerance }

@Test func designTableIsComplete() {
    #expect(Sample.all.count == 300)
    #expect(Set(Sample.all.map { $0.part + " " + $0.way }).count == 6)
}

@Test func movesFollowTheDesignTable() {
    for sample in Sample.all {
        let n = sample.numbers, name = sample.testDescription
        let full = sample.part == "graph" ? Motion.graphDuration : Motion.toolsDuration
        let origin = switch sample.way {
        case "open": 0.0
        case "close": 1.0
        default: Motion.Trip(from: 0, to: 1, fullDuration: full, start: 0).progress(at: 0.090)
        }
        let trip = Motion.Trip(from: origin, to: sample.way == "open" ? 1 : 0, fullDuration: full, start: 0)
        #expect(isClose(trip.duration * 1000, n[1]!, 0.001), "\(name)")
        let progress = trip.progress(at: n[0]! / 1000)
        #expect(isClose(progress, n[2]!, 0.00001), "\(name)")
        if sample.part == "graph" {
            let graph = Motion.Graph(progress: progress)
            #expect(isClose(graph.width, n[3]!, 0.001) && isClose(graph.height, n[4]!, 0.001), "\(name)")
            #expect(isClose(graph.captionOffset, n[5]!, 0.001) && isClose(graph.blockHeight, n[6]!, 0.001), "\(name)")
        } else {
            let tools = Motion.Tools(progress: progress)
            #expect(isClose(Motion.Tools.height(compact: 114, list: 270.5, progress: progress), n[6]!, 0.001), "\(name)")
            #expect(isClose(tools.compactOpacity, n[7]!, 0.00001) && isClose(tools.compactOffset, n[8]!, 0.001), "\(name)")
            #expect(isClose(tools.listOpacity, n[9]!, 0.00001) && isClose(tools.listOffset, n[10]!, 0.001), "\(name)")
        }
    }
}

/// The captions leave before the graph grows: the two never touch.
@Test func graphNeverReachesItsCaptions() {
    for step in 0...1000 {
        let graph = Motion.Graph(progress: Double(step) / 1000)
        // Captions are 83 points wide at each end of 340.
        let overlapsSideways = graph.width / 2 > 340 / 2 - 83
        #expect(!overlapsSideways || graph.height <= graph.captionOffset, "progress \(step)")
    }
}

@Test func aTripStartsWhereThePartIsAndEndsOnTheTarget() {
    for origin in stride(from: 0.0, through: 1, by: 0.05) {
        for target in [0.0, 1] {
            let trip = Motion.Trip(from: origin, to: target, fullDuration: 0.3, start: 10)
            #expect(trip.progress(at: 10) == origin || !trip.isWorthwhile)
            #expect(trip.progress(at: 9.9) == origin || !trip.isWorthwhile)
            #expect(trip.progress(at: 10 + trip.duration) == target)
            #expect(trip.progress(at: 99) == target)
        }
    }
}

// MARK: The clock

@MainActor private func spin(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

@MainActor @Test func travelReachesItsEndThenStops() {
    let travel = Travel(duration: 0.1, reducesMotion: { false })
    travel.move(to: true)
    #expect(travel.isMoving && travel.progress < 0.5)
    spin(0.4)
    #expect(travel.progress == 1 && !travel.isMoving)
}

@MainActor @Test func travelTurnsBackFromWhereItIs() {
    let travel = Travel(duration: 0.3, reducesMotion: { false })
    travel.move(to: true)
    spin(0.09)
    let highest = travel.progress
    #expect(highest > 0 && highest < 1)
    var seen: [Double] = []
    let watch = travel.$progress.sink { seen.append($0) }
    travel.move(to: false)
    #expect(travel.progress == highest)
    spin(0.5)
    withExtendedLifetime(watch) {}
    #expect(seen == seen.sorted(by: >))
    #expect(seen.first == highest && seen.last == 0 && !travel.isMoving)
}

@MainActor @Test func travelKeepsTheLastOfManyClicks() {
    let travel = Travel(duration: 0.1, reducesMotion: { false })
    for click in 1...9 { travel.move(to: !click.isMultiple(of: 2)); spin(0.01) }
    spin(0.4)
    #expect(travel.progress == 1 && !travel.isMoving)
}

@MainActor @Test func closingTheMenuFinishesTheMove() {
    let travel = Travel(duration: 5, reducesMotion: { false })
    travel.move(to: true)
    travel.finish()
    #expect(travel.progress == 1 && !travel.isMoving)
}

@MainActor @Test func reduceMotionGoesStraightToTheEnd() {
    let travel = Travel(duration: 5, reducesMotion: { true })
    travel.move(to: true)
    #expect(travel.progress == 1 && !travel.isMoving)
}

@MainActor @Test func theTwoPartsMoveOnTheirOwn() {
    let layout = MenuLayout()
    layout.toggleList()
    #expect(layout.tools.target == 1 && layout.graph.target == 0)
    layout.toggleGraph()
    layout.toggleList()
    #expect(layout.tools.target == 0 && layout.graph.target == 1)
    #expect(layout.showsGraph && !layout.showsList)
    layout.menuClosed()
    #expect(layout.tools.progress == 0 && layout.graph.progress == 1)
}
