import AppKit
import AVFoundation
import FacetCore
import FacetHardware
import SwiftUI

/// Live image and histogram, or the reason there is none.
struct PreviewSection: View {
    @ObservedObject var preview: PreviewModel
    let connected: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Color.black
                if connected && preview.state == .live {
                    PreviewLayerView(grabber: preview.grabber, toned: !preview.tone.isNeutral)
                } else {
                    placeholder
                }
            }
            // A fixed height: the menu bar window sizes itself from ideal heights.
            .frame(height: 164)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            if connected {
                HistogramView(histogram: preview.histogram)
                ToneSliders(preview: preview).disabled(preview.state != .live)
            }
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if !connected {
            message("Connect the Opal C1 to see the preview.", icon: "video.slash")
        } else {
            switch preview.state {
            case .denied: message("Camera access denied. Allow Facet in System Settings › Privacy & Security › Camera.", icon: "lock")
            case .busy: message("No image from the camera. Trying again…", icon: "exclamationmark.triangle")
            case .off, .starting, .live: ProgressView().controlSize(.small).colorScheme(.dark)
            }
        }
    }

    private func message(_ text: LocalizedStringKey, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.title2)
            Text(text).font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(12)
    }
}

/// Prototype of settings the camera does not have: they change the preview, not what other apps receive.
private struct ToneSliders: View {
    @ObservedObject var preview: PreviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Shadows", value: preview.tone.shadows) { Tone(shadows: $0, highlights: preview.tone.highlights) }
            row("Highlights", value: preview.tone.highlights) { Tone(shadows: preview.tone.shadows, highlights: $0) }
            HStack {
                Text("Trial: only visible in this preview.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { preview.tone = Tone() }.controlSize(.small).disabled(preview.tone.isNeutral)
            }
        }
        .padding(.top, 4)
    }

    private func row(_ title: LocalizedStringKey, value: Int, tone: @escaping (Int) -> Tone) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(value == 0 ? "0" : String(format: "%+d", value)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { Double(value) }, set: { preview.tone = tone(Int($0.rounded())) }),
                   in: Double(Tone.range.lowerBound)...Double(Tone.range.upperBound))
                .controlSize(.small)
                .accessibilityLabel(Text(title))
        }
    }
}

/// Dark on the left, bright on the right. Red, green and blue areas under a luma line. The two
/// ends where detail is lost are marked, and fill up with the share of the image that fell there.
struct HistogramView: View {
    /// Below this share, a dark corner or a lamp is no reason to change the settings.
    private static let alertShare = 0.01
    /// Share of the image that fills a marker to the top.
    private static let fullShare = 0.1
    let histogram: ImageHistogram?

    var body: some View {
        VStack(spacing: 3) {
            Canvas { context, size in
                let crushed = ImageHistogram.crushedLevels, burnt = ImageHistogram.burntLevels
                let ends = [
                    (CGRect(x: 0, y: 0, width: size.width * (crushed.upperBound + 1) / 256, height: size.height), histogram?.crushedShare ?? 0),
                    (CGRect(x: size.width * burnt.lowerBound / 256, y: 0, width: size.width * (256 - burnt.lowerBound) / 256, height: size.height), histogram?.burntShare ?? 0),
                ]
                for (end, _) in ends { context.fill(Path(end), with: .color(.primary.opacity(0.1))) }
                if let histogram, histogram.displayPeak > 0 {
                    let peak = Double(histogram.displayPeak)
                    for (bins, color) in [(histogram.red, Color.red), (histogram.green, .green), (histogram.blue, .blue)] {
                        var area = Self.line(bins, peak: peak, in: size)
                        area.addLine(to: CGPoint(x: size.width, y: size.height))
                        area.addLine(to: CGPoint(x: 0, y: size.height))
                        area.closeSubpath()
                        context.fill(area, with: .color(color.opacity(0.35)))
                    }
                    context.stroke(Self.line(histogram.luma, peak: peak, in: size), with: .color(.primary), lineWidth: 1)
                }
                for (end, share) in ends where share >= Self.alertShare {
                    let height = size.height * max(0.15, min(1, share / Self.fullShare))
                    context.fill(Path(CGRect(x: end.minX, y: size.height - height, width: end.width, height: height)), with: .color(.orange))
                }
            }
            .frame(height: 54)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .accessibilityLabel(Text("Histogram"))
            HStack {
                end("Too dark", share: histogram?.crushedShare)
                Spacer()
                end("Burnt", share: histogram?.burntShare)
            }
            .font(.caption)
        }
    }

    private func end(_ name: LocalizedStringKey, share: Double?) -> some View {
        let alert = (share ?? 0) >= Self.alertShare
        return HStack(spacing: 3) {
            if alert { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            Text(name)
            Text(share.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "-").monospacedDigit()
        }
        .foregroundStyle(alert ? .primary : .secondary)
        .accessibilityElement(children: .combine)
    }

    private static func line(_ bins: [Int], peak: Double, in size: CGSize) -> Path {
        Path { path in
            path.addLines(bins.enumerated().map { index, count in
                CGPoint(x: size.width * Double(index) / Double(bins.count - 1),
                        y: size.height * (1 - min(1, Double(count) / peak)))
            })
        }
    }
}

/// Mirrored, like the self-view of video call apps. The toned frames cover the camera's own.
private struct PreviewLayerView: NSViewRepresentable {
    let grabber: FrameGrabber
    let toned: Bool

    func makeNSView(context: Context) -> MirroredLayerView {
        let camera = grabber.makePreviewLayer(), tone = grabber.makeToneLayer()
        camera.videoGravity = .resizeAspectFill
        tone.videoGravity = .resizeAspectFill
        return MirroredLayerView(camera: camera, tone: tone)
    }

    func updateNSView(_ view: MirroredLayerView, context: Context) { view.showsTone = toned }

    final class MirroredLayerView: NSView {
        private let camera: CALayer, tone: CALayer

        var showsTone = false {
            didSet { withoutAnimation { tone.isHidden = !showsTone } }
        }

        init(camera: CALayer, tone: CALayer) {
            self.camera = camera
            self.tone = tone
            super.init(frame: .zero)
            wantsLayer = true
            tone.isHidden = true
            for content in [camera, tone] {
                content.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
                layer?.addSublayer(content)
            }
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            withoutAnimation {
                for content in [camera, tone] {
                    content.bounds = bounds
                    content.position = CGPoint(x: bounds.midX, y: bounds.midY)
                }
            }
        }

        private func withoutAnimation(_ change: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            change()
            CATransaction.commit()
        }
    }
}

/// Reports whether the window holding this view is on screen, and keeps it as tall as the menu. `onAppear` and `onDisappear`
/// follow the life of the view, which a menu bar window may keep between two openings.
struct WindowVisibility: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> NSView { Probe(onChange: onChange) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        private static let tolerance: CGFloat = 12
        private let onChange: @MainActor (Bool) -> Void
        private var observer: NSObjectProtocol?

        init(onChange: @escaping @MainActor (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            if let window {
                observer = NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
                ) { [weak self] _ in MainActor.assumeIsolated { self?.report() } }
            }
            report()
        }

        private func report() {
            onChange(window?.occlusionState.contains(.visible) ?? false)
            fitWindow()
        }

        override func layout() {
            super.layout()
            fitWindow()
        }

        /// The menu bar window grows with its content but does not shrink with it, as when the
        /// camera is unplugged: the menu then floats in the middle of an empty panel. This view
        /// is the menu's background, so it has the menu's height. Once shrunk here, the window also
        /// has to grow here: SwiftUI may still believe it is tall enough.
        private func fitWindow() {
            // Later: a window must not be resized during its own layout.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, self.bounds.height > 0 else { return }
                let spare = window.frame.height - self.bounds.height
                guard abs(spare) > Self.tolerance else { return }
                var frame = window.frame
                frame.origin.y += spare
                frame.size.height -= spare
                window.setFrame(frame, display: true)
            }
        }
    }
}
