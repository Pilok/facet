import QuartzCore
import SwiftUI

/// The curves of the two moving parts of the menu. Pure functions of a progress from 0 to 1,
/// tested against the design's own table (`Tests/FacetTests/motion.csv`).
enum Motion {
    static let graphDuration = 0.300
    static let toolsDuration = 0.265

    static func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    /// The histogram: its captions move down first, then the graph grows into the room they left.
    struct Graph: Equatable {
        static let smallHeight = 34.0, captionDrop = 72.0
        let width, height, captionOffset, blockHeight: Double

        init(progress: Double) {
            let growth = Motion.smooth(max(0, min(1, (progress - 0.42) / 0.58)))
            width = 158 + 182 * growth
            height = Self.smallHeight + 32 * growth
            captionOffset = Self.captionDrop * progress
            blockHeight = Self.smallHeight + Self.captionDrop * progress
        }
    }

    /// The settings: the single scale fades out while the full list comes in.
    struct Tools: Equatable {
        let compactOpacity, compactOffset, listOpacity, listOffset: Double

        init(progress: Double) {
            compactOpacity = max(0, 1 - 2.7 * progress)
            compactOffset = -6 * progress
            listOpacity = min(1, 1.6 * progress)
            listOffset = -8 * (1 - progress)
        }

        static func height(compact: Double, list: Double, progress: Double) -> Double { compact + (list - compact) * progress }
    }

    /// One way from where the part is now to an end. A shorter way takes less time.
    struct Trip {
        /// Under this, about one image, there is nothing to see.
        static let shortest = 0.015
        let origin, target, duration, start: Double

        init(from origin: Double, to target: Double, fullDuration: Double, start: Double) {
            self.origin = origin
            self.target = target
            self.start = start
            duration = fullDuration * abs(target - origin).squareRoot()
        }

        var isWorthwhile: Bool { duration > Self.shortest }
        func isOver(at time: Double) -> Bool { time - start >= duration }

        func progress(at time: Double) -> Double {
            isOver(at: time) ? target : origin + (target - origin) * Motion.smooth(max(0, (time - start) / duration))
        }
    }
}

/// Progress of one moving part. Each part has its own, watched only by the view that moves,
/// so the menu is not redrawn at every image. No clock runs at rest.
@MainActor
final class Travel: ObservableObject {
    @Published private(set) var progress = 0.0
    private(set) var target = 0.0
    private let fullDuration: Double
    private let reducesMotion: @MainActor () -> Bool
    private var clock: Timer?

    init(duration: Double, reducesMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        fullDuration = duration
        self.reducesMotion = reducesMotion
    }

    var isMoving: Bool { clock != nil }

    /// Leaves from the progress on screen, so a change of mind halfway never jumps.
    func move(to open: Bool) {
        stopClock()
        target = open ? 1 : 0
        let trip = Motion.Trip(from: progress, to: target, fullDuration: fullDuration, start: CACurrentMediaTime())
        guard trip.isWorthwhile, !reducesMotion() else { return finish() }
        // Keeps itself until the end of the move, a fraction of a second later.
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { _ in
            MainActor.assumeIsolated { self.advance(trip) }
        }
        clock = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func advance(_ trip: Motion.Trip) {
        let now = CACurrentMediaTime()
        progress = trip.progress(at: now)
        if trip.isOver(at: now) { stopClock() }
    }

    /// Goes to the end at once, as when the menu closes halfway.
    func finish() {
        stopClock()
        if progress != target { progress = target }
    }

    private func stopClock() {
        clock?.invalidate()
        clock = nil
    }
}

/// The graph above, its captions below. Both are laid out for the width of the panel.
struct ExpandingGraph<Wave: View, Captions: View>: View {
    @ObservedObject var travel: Travel
    let wave: Wave
    let captions: Captions

    var body: some View {
        let shape = Motion.Graph(progress: travel.progress)
        ZStack(alignment: .top) {
            wave.frame(width: shape.width, height: shape.height)
            captions
                .frame(width: MenuMetrics.innerWidth, height: Motion.Graph.smallHeight)
                .offset(y: shape.captionOffset)
        }
        .frame(width: MenuMetrics.innerWidth, height: shape.blockHeight, alignment: .top)
    }
}

/// The single scale and the full list, one fading into the other. Each is drawn as one image, so
/// its text fades and moves in one piece: nothing backed by AppKit may go inside.
struct ExpandingTools<Compact: View, List: View>: View {
    @ObservedObject var travel: Travel
    let showsList: Bool
    let compactHeight, listHeight: Double
    let compact: Compact
    let list: List

    var body: some View {
        let progress = travel.progress, look = Motion.Tools(progress: progress)
        ZStack(alignment: .top) {
            if progress < 1 {
                part(compact, opacity: look.compactOpacity, offset: look.compactOffset, isActive: !showsList)
            }
            if progress > 0 {
                part(list, opacity: look.listOpacity, offset: look.listOffset, isActive: showsList)
            }
        }
        .frame(width: MenuMetrics.innerWidth,
               height: Motion.Tools.height(compact: compactHeight, list: listHeight, progress: progress), alignment: .top)
        .clipped()
    }

    private func part(_ view: some View, opacity: Double, offset: Double, isActive: Bool) -> some View {
        view.fixedSize(horizontal: false, vertical: true)
            .drawingGroup()
            .opacity(opacity)
            .offset(y: offset)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
    }
}
