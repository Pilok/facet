import AppKit
import AVFoundation
import FacetCore
import FacetHardware
import SwiftUI

/// Live image and histogram, or the reason there is none.
struct PreviewSection: View {
    private static let imageHeight = 198.0
    @ObservedObject var preview: PreviewModel
    let layout: MenuLayout
    let connected: Bool
    let hasSeenCamera: Bool
    @Environment(\.paint) private var paint

    var body: some View {
        if connected {
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    if preview.state == .live {
                        PreviewLayerView(grabber: preview.grabber)
                    } else {
                        placeholder
                    }
                }
                // A fixed height: the menu bar window sizes itself from ideal heights.
                .frame(width: MenuMetrics.imageWidth, height: Self.imageHeight)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                if hasHistogram { HistogramButton(histogram: preview.histogram, layout: layout) }
            }
        } else if hasSeenCamera {
            message("Connect the Opal C1 to see the preview.", icon: "video.slash", color: paint.signal).padding(.vertical, 24)
        } else {
            welcome.padding(.vertical, 24)
        }
    }

    /// First launch without a camera: nothing is wrong yet, so nothing is coral.
    private var welcome: some View {
        VStack(spacing: 10) {
            Image(systemName: "cable.connector").font(.title2).foregroundStyle(paint.value).accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Plug in your Opal C1").font(.system(size: 16, weight: .semibold))
                Text("Your preset will then apply by itself.").foregroundStyle(paint.fog)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20)
    }

    /// Kept while the camera starts, without figures: the menu must not grow each time it opens.
    private var hasHistogram: Bool {
        switch preview.state {
        case .off, .booting, .starting, .live: true
        case .denied, .busy: false
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        // Always the light coral: the image is black in both looks.
        let signal = Paint(light: false).signal
        switch preview.state {
        case .denied: message("Allow Facet in System Settings › Privacy & Security › Camera.", icon: "lock", color: signal)
        case .busy: message("No image. Trying again…", icon: "video.slash", color: signal)
        case .booting:
            VStack(spacing: 10) {
                spinner
                Text("The C1 is starting…").foregroundStyle(.white)
            }
        case .off, .starting, .live: spinner
        }
    }

    private var spinner: some View { ProgressView().controlSize(.small).colorScheme(.dark) }

    private func message(_ text: LocalizedStringKey, icon: String, color: Color) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.title2).accessibilityHidden(true)
            Text(text).multilineTextAlignment(.center)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 20)
    }
}

// MARK: Histogram

/// Dark on the left, bright on the right, with the shares of the image that lose detail at each end.
/// A click makes it larger.
struct HistogramButton: View {
    /// Below this share, a dark corner or a lamp is no reason to change the settings.
    nonisolated static let alertShare = 0.01
    /// Share of the image that fills a marker to the top.
    nonisolated static let fullShare = 0.1
    let histogram: ImageHistogram?
    let layout: MenuLayout
    @Environment(\.paint) private var paint

    var body: some View {
        Button { layout.toggleGraph() } label: {
            ExpandingGraph(travel: layout.graph, wave: Wave(histogram: histogram), captions: captions)
                .inset()
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Histogram"))
        .accessibilityValue(Text("Too dark") + Text(verbatim: " \(Self.text(histogram?.crushedShare)), ") + Text("Burnt") + Text(verbatim: " \(Self.text(histogram?.burntShare))"))
        .help(Text("Enlarge or reduce the histogram"))
    }

    private var captions: some View {
        HStack(spacing: 8) {
            end("Too dark", share: histogram?.crushedShare, alignment: .leading)
            Spacer(minLength: 0)
            end("Burnt", share: histogram?.burntShare, alignment: .trailing)
        }
    }

    private func end(_ name: LocalizedStringKey, share: Double?, alignment: HorizontalAlignment) -> some View {
        let alert = Self.isAlert(share)
        return VStack(alignment: alignment, spacing: 2) {
            HStack(spacing: 3) {
                if alert { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)) }
                Text(verbatim: Self.text(share)).font(.system(size: 14, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize()
            }
            Text(name).font(.system(size: 12.5, weight: .medium)).lineLimit(1).fixedSize()
                .foregroundStyle(alert ? paint.signal : paint.fog)
        }
        .foregroundStyle(alert ? paint.signal : paint.ink)
        .frame(width: 83, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    /// On the exact share. `text` rounds down, so the alert and "1 %" come together.
    nonisolated static func isAlert(_ share: Double?) -> Bool { (share ?? 0) >= alertShare }

    nonisolated static func text(_ share: Double?) -> String {
        share.map { $0.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down)) } ?? "-"
    }

    /// Height of a marker, as a part of the graph's.
    nonisolated static func fill(_ share: Double) -> Double { max(0.15, min(1, share / fullShare)) }
}

/// Red, green and blue areas under a luma line, drawn again at each size. Nothing without a measure.
private struct Wave: View {
    private static let red = Color(red: 0.98, green: 0.29, blue: 0.44)
    private static let green = Color(red: 0.03, green: 0.73, blue: 0.59)
    private static let blue = Color(red: 0.25, green: 0.44, blue: 1)
    let histogram: ImageHistogram?
    @Environment(\.paint) private var paint

    var body: some View {
        Canvas { context, size in
            guard let histogram else { return }
            let peak = Double(max(1, histogram.displayPeak))
            for (bins, color) in [(histogram.red, Self.red), (histogram.green, Self.green), (histogram.blue, Self.blue)] {
                var path = Self.line(bins, peak: peak, in: size)
                context.stroke(path, with: .color(color.opacity(0.8)), lineWidth: 0.9)
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .linearGradient(Gradient(colors: [color.opacity(0.44), color.opacity(0.03)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            context.stroke(Self.line(histogram.luma, peak: peak, in: size), with: .color(paint.ink.opacity(0.75)), lineWidth: 1)
            for (x, share) in [(0, histogram.crushedShare), (size.width - 4, histogram.burntShare)] where HistogramButton.isAlert(share) {
                let height = size.height * HistogramButton.fill(share)
                context.fill(Path(roundedRect: CGRect(x: x, y: size.height - height, width: 4, height: height), cornerRadius: 2),
                             with: .color(paint.signal))
            }
        }
        .accessibilityHidden(true)
    }

    /// Square roots, so that small tones stay visible next to a tall one.
    private static func line(_ bins: [Int], peak: Double, in size: CGSize) -> Path {
        Path { path in
            path.addLines(bins.enumerated().map { index, count in
                CGPoint(x: size.width * Double(index) / Double(bins.count - 1),
                        y: size.height - 1 - min(1, (Double(count) / peak).squareRoot() * 0.94) * (size.height - 2))
            })
        }
    }
}

/// Mirrored, like the self-view of video call apps.
private struct PreviewLayerView: NSViewRepresentable {
    let grabber: FrameGrabber

    func makeNSView(context: Context) -> MirroredLayerView { MirroredLayerView(camera: grabber.makePreviewLayer()) }
    func updateNSView(_ view: MirroredLayerView, context: Context) {}

    final class MirroredLayerView: NSView {
        private let camera: AVCaptureVideoPreviewLayer

        init(camera: AVCaptureVideoPreviewLayer) {
            self.camera = camera
            super.init(frame: .zero)
            wantsLayer = true
            camera.videoGravity = .resizeAspectFill
            camera.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
            layer?.addSublayer(camera)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            camera.bounds = bounds
            camera.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }
    }
}
