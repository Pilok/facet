import SwiftUI

enum MenuMetrics {
    static let width = 380.0
    static let margin = 14.0
    /// Text and controls sit a little further in than the image.
    static let inset = 6.0
    static let innerWidth = width - 2 * (margin + inset)
    static let imageWidth = width - 2 * margin
    /// Kept free under the menu when it is as tall as the screen allows.
    static let screenMargin = 38.0
}

/// The whole menu, as tall as its content and no taller than the screen. One scroll view in all
/// cases: swapping views when the limit is crossed would restart the preview.
///
/// Two rules keep the fixed lines still while a part moves. The height given to the window is a
/// whole number of points, with the spare fraction at the bottom. And it is a fixed height: the
/// menu bar window follows a fixed height by itself, but collapses on a flexible one.
struct FittedPanel<Content: View>: View {
    let limit: Double
    @ViewBuilder let content: Content

    var body: some View {
        CappedHeight(limit: limit) {
            ScrollView(.vertical) {
                WholeHeight { content }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct WholeHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: size.width, height: ceil(size.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
}

private struct CappedHeight: Layout {
    let limit: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let content = subviews[0].sizeThatFits(ProposedViewSize(width: MenuMetrics.width, height: nil))
        return CGSize(width: MenuMetrics.width, height: min(limit.rounded(.down), content.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// The background of the whole menu. Reports whether its window is on screen, and how tall the menu
/// may be there: `onAppear` and `onDisappear` follow the life of the view, which a menu bar window may
/// keep between two openings. Gives the window the menu's light or dark look, for its frame and its pop-up menus.
///
/// It also keeps the window as tall as the menu, from its top edge and in the same image. macOS alone
/// leaves it too tall when the menu shrinks (apps built by SwiftPM) and too short when the menu grows
/// during a drag; the menu is then centered in it, and everything shifts. See `scripts/measure-menu.sh`.
///
/// And it keeps the first click after a choice in a pull-down menu. In apps built by SwiftPM, a button added
/// by that choice, such as an answer to "Save first?", ignored it. Asking the window what is under any point,
/// once the pull-down menu is closed, is enough.
struct WindowVisibility: NSViewRepresentable {
    let light: Bool
    let onRoom: @MainActor (Double) -> Void
    let onChange: @MainActor (Bool) -> Void

    @MainActor static func room(on screen: NSScreen?) -> Double {
        ((screen ?? .main)?.visibleFrame.height ?? 758) - MenuMetrics.screenMargin
    }

    func makeNSView(context: Context) -> NSView { Probe(light: light, onRoom: onRoom, onChange: onChange) }
    func updateNSView(_ view: NSView, context: Context) { (view as? Probe)?.light = light }

    private final class Probe: NSView {
        private let onRoom: @MainActor (Double) -> Void
        private let onChange: @MainActor (Bool) -> Void
        private var observers: [NSObjectProtocol] = []
        private var isFitting = false

        var light: Bool { didSet { if light != oldValue { dress() } } }

        init(light: Bool, onRoom: @escaping @MainActor (Double) -> Void, onChange: @escaping @MainActor (Bool) -> Void) {
            self.light = light
            self.onRoom = onRoom
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            observers.forEach(center.removeObserver)
            observers = []
            if let window {
                observers = [
                    center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.report() }
                    },
                    center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                        // The default mode comes back once the pull-down menu is closed.
                        RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { _ = self?.window?.contentView?.hitTest(.zero) } }
                    },
                ]
            }
            dress()
            report()
        }

        private func dress() { window?.appearance = NSAppearance(named: light ? .aqua : .darkAqua) }

        private func report() {
            if let window { onRoom(WindowVisibility.room(on: window.screen)) }
            onChange(window?.occlusionState.contains(.visible) ?? false)
            fitWindow()
        }

        override func layout() {
            super.layout()
            fitWindow()
        }

        private func fitWindow() {
            guard !isFitting, let window, bounds.height > 0 else { return }
            let spare = window.frame.height - bounds.height
            guard abs(spare) * window.backingScaleFactor >= 1 else { return }
            isFitting = true
            defer { isFitting = false }
            var frame = window.frame
            frame.origin.y += spare
            frame.size.height -= spare
            window.setFrame(frame, display: true)
        }
    }
}
