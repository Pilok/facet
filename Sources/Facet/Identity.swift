import SwiftUI

/// The colours of the menu. Dark is the only one offered: light is not finished.
struct Paint: Equatable {
    static let carbon = Color(red: 0.067, green: 0.071, blue: 0.076)
    let light: Bool

    var paper: Color { light ? Color(red: 0.961, green: 0.961, blue: 0.949) : Self.carbon }
    var ink: Color { light ? Self.carbon : Color(red: 0.97, green: 0.973, blue: 0.966) }
    /// Selection and main action.
    var salt: Color { light ? Color(red: 1, green: 0.86, blue: 0.30) : Color(red: 0.986, green: 0.96, blue: 0.63) }
    /// A value the user can change.
    var value: Color { light ? Color(red: 0.42, green: 0.30, blue: 0.01) : salt }
    /// Icons at rest and secondary text.
    var fog: Color { light ? Color(red: 0.29, green: 0.30, blue: 0.32) : Color(white: 0.78) }
    /// Warnings and destructive actions. Never used without a sign or a text.
    var signal: Color { light ? Color(red: 0.69, green: 0.16, blue: 0.10) : Color(red: 1, green: 137 / 255, blue: 120 / 255) }
    /// The camera's name and its grid of holes.
    var device: Color { light ? Color(red: 0.36, green: 0.37, blue: 0.39) : Color(red: 162 / 255, green: 164 / 255, blue: 168 / 255) }
    var rule: Color { ink.opacity(0.135) }
    var neutral: Color { light ? Color(white: 0.89) : Color.white.opacity(0.1) }
}

extension EnvironmentValues {
    var paint: Paint { Paint(light: colorScheme == .light) }
}

/// The F of Facet, or the twelve holes of the C1 it comes from.
struct Mark: View {
    enum Style { case logo, grid }
    var style = Style.logo
    @Environment(\.paint) private var paint

    var body: some View {
        Canvas { context, size in
            for cell in Self.cells(style, in: size) {
                let color = style == .grid ? paint.device : (cell.isAccent ? paint.salt : paint.ink)
                context.fill(Path(roundedRect: cell.rect, cornerRadius: cell.rect.height / 2), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }

    /// Holes of 6 on a pitch of 8, four by three. In the logo, the first ones of each row join into a bar.
    static func cells(_ style: Style, in size: CGSize) -> [(rect: CGRect, isAccent: Bool)] {
        let scale = min(size.width / 30, size.height / 22)
        let origin = CGPoint(x: (size.width - scale * 30) / 2, y: (size.height - scale * 22) / 2)
        func cell(_ x: Int, _ y: Int, length: Int = 1) -> CGRect {
            CGRect(x: origin.x + scale * Double(x * 8), y: origin.y + scale * Double(y * 8),
                   width: scale * Double(6 + (length - 1) * 8), height: scale * 6)
        }
        switch style {
        case .grid: return (0..<3).flatMap { y in (0..<4).map { (cell($0, y), false) } }
        case .logo: return [(cell(0, 0, length: 3), false), (cell(3, 0), true),
                            (cell(0, 1, length: 2), false), (cell(2, 1), false),
                            (cell(0, 2), false)]
        }
    }

    /// The F for the menu bar. A template image: macOS picks its colour, and keeps the lighter shade of `dimmed`.
    static func menuBarImage(dimmed: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: true) { bounds in
            NSColor.black.withAlphaComponent(dimmed ? 0.45 : 1).setFill()
            for cell in cells(.logo, in: bounds.size) {
                NSBezierPath(roundedRect: cell.rect, xRadius: cell.rect.height / 2, yRadius: cell.rect.height / 2).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Facet's own icons, drawn on a 24 point square in the current foreground colour.
struct Glyph: View {
    enum Name: CaseIterable { case exposure, brightness, contrast, temperature, saturation, sharpness, focus, auto, preset, list }
    let name: Name

    init(_ name: Name) { self.name = name }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 24
            context.scaleBy(x: scale, y: scale)
            Pen(context: context).draw(name)
        }
        .accessibilityHidden(true)
    }

    private struct Pen {
        let context: GraphicsContext

        func draw(_ name: Name) {
            switch name {
            case .exposure:
                arc(12, 12, 9.25, 0, 360)
                line([(5.5, 18.5), (18.5, 5.5)], 1.4)
                line([(6.7, 8.35), (10.1, 8.35)], 1.35)
                line([(8.4, 6.65), (8.4, 10.05)], 1.35)
                line([(13.7, 15.65), (17.1, 15.65)], 1.35)
            case .brightness:
                arc(12, 12, 5.2, 0, 360)
                for ray in 0..<12 {
                    let angle = Double(ray) * .pi / 6
                    dot(12 + 9.6 * cos(angle), 12 + 9.6 * sin(angle), 1.15)
                }
            case .contrast:
                arc(12, 12, 9.1, 0, 360)
                arc(12, 12, 8.95, 90, 270, filled: true)
                for row in 0..<3 { dot(16, 8 + Double(row) * 4, 0.83) }
            case .temperature:
                arc(12, 11.8, 5.4, 180, 360)
                line([(2, 12), (22, 12)])
                line([(5, 16.3), (19, 16.3)])
                line([(8.5, 20.4), (15.5, 20.4)])
                for ray in 1...5 {
                    let angle = Double(ray) * .pi / 6
                    dot(12 + 9.45 * cos(angle), 12 - 9.45 * sin(angle), 1.04)
                }
            case .saturation:
                arc(12, 8.2, 5.45, 0, 360)
                arc(7.8, 15.15, 5.45, 0, 360)
                arc(16.2, 15.15, 5.45, 0, 360)
            case .sharpness:
                line([(2, 19.8), (12, 3), (22, 19.8), (2, 19.8)])
                line([(8.3, 19.7), (12, 12.9), (15.7, 19.7)])
            case .focus:
                for quarter in 0..<4 { arc(12, 12, 9.4, Double(quarter) * 90 + 17, Double(quarter) * 90 + 73) }
                arc(12, 12, 4.55, 0, 360)
                dot(12, 12, 1.22)
            case .auto:
                line([(3, 18), (8.2, 5.8), (13.4, 18)])
                line([(5, 14), (11.3, 14)])
                for quarter in 0..<4 { arc(18, 9, 3.8, Double(quarter) * 90 + 16, Double(quarter) * 90 + 74) }
            case .preset:
                line([(2, 8.4), (12, 3), (22, 8.4), (12, 13.8), (2, 8.4)])
                line([(2, 14.5), (12, 20), (22, 14.5)])
            case .list:
                for y in [5.0, 12, 19] {
                    dot(3.2, y, 1.65)
                    line([(8, y), (21, y)], 2)
                }
            }
        }

        private func line(_ points: [(Double, Double)], _ width: Double = 1.65) {
            stroke(Path { $0.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) }, width)
        }

        private func arc(_ x: Double, _ y: Double, _ radius: Double, _ from: Double, _ to: Double, filled: Bool = false) {
            var path = Path()
            path.addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
            guard filled else { return stroke(path, 1.65) }
            path.closeSubpath()
            context.fill(path, with: .foreground)
        }

        private func dot(_ x: Double, _ y: Double, _ radius: Double) {
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .foreground)
        }

        private func stroke(_ path: Path, _ width: Double) {
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
    }
}
