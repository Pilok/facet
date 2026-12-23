import SwiftUI

/// The satin finish of a button: one shape gives both its lit edge and its shadow.
struct Surface<S: InsettableShape>: View {
    let shape: S
    let color: Color
    /// Off for a plain fill, as under the pointer.
    var raised = true
    var pressed = false
    var neutral = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if raised {
            shape.fill(color)
                .overlay(shape.fill(Self.shine).opacity(neutral ? 0.40 : 0.80))
                .overlay(shape.strokeBorder(Self.rim, lineWidth: 0.6).opacity(neutral ? 0.48 : 0.85))
                .compositingGroup()
                .shadow(color: .black.opacity(pressed ? 0.12 : (scheme == .light ? 0.16 : 0.45)),
                        radius: pressed ? 0.4 : 1.55, y: pressed ? 0.2 : 1.25)
        } else {
            shape.fill(color)
        }
    }

    private static var shine: LinearGradient {
        LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.025), .black.opacity(0.095)], startPoint: .top, endPoint: .bottom)
    }

    private static var rim: LinearGradient {
        LinearGradient(colors: [.white.opacity(0.49), .white.opacity(0.03), .black.opacity(0.23)], startPoint: .top, endPoint: .bottom)
    }
}

struct ActionStyle: ButtonStyle {
    enum Role { case primary, secondary, destructive }
    var role = Role.primary
    @Environment(\.paint) private var paint
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(text)
            .padding(.horizontal, 13)
            .frame(height: 29)
            .background { Surface(shape: Capsule(), color: fill, pressed: configuration.isPressed, neutral: role == .secondary) }
            .contentShape(Capsule())
            .fixedSize()
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.48)
    }

    private var text: Color {
        switch role {
        case .primary: Paint.carbon
        case .secondary: paint.ink
        case .destructive: paint.light ? .white : Paint.carbon
        }
    }

    private var fill: Color {
        switch role {
        case .primary: paint.salt
        case .secondary: paint.neutral
        case .destructive: paint.signal
        }
    }
}

/// The track is sunk in the panel. Only the knob has a shadow, cut by the track.
struct FocusSwitch: ToggleStyle {
    @Environment(\.paint) private var paint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(isOn ? paint.salt : Color(white: paint.light ? 0.73 : 0.31))
                .overlay(Capsule().strokeBorder(Paint.carbon.opacity(0.10), lineWidth: 0.5))
                .frame(width: 40, height: 22)
                .overlay {
                    Circle()
                        .fill(isOn ? Paint.carbon : .white)
                        .frame(width: 16, height: 16)
                        .shadow(color: .black.opacity(isOn ? 0.18 : 0.26), radius: 0.7, y: 0.7)
                        .offset(x: isOn ? 9 : -9)
                }
                .clipShape(Capsule())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: isOn)
                .frame(width: 42, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

/// Where the dots and the thumb of a scale go. Pure, so that it is tested without a window.
struct ScaleGeometry {
    /// Room for half a thumb at each end.
    static let inset = 7.0
    /// A press this close to the thumb takes it where it is, instead of moving it under the pointer.
    static let grabRadius = 8.0
    /// Shift slows the thumb down.
    static let fineRatio = 0.1

    let limits: ClosedRange<Int>
    /// Whole width, insets included.
    let width: Double

    private var length: Double { width - 2 * Self.inset }
    private var span: Double { Double(limits.upperBound - limits.lowerBound) }

    /// One interval per value on a short scale, else a round number that fits the width.
    var intervals: Int { span <= 20 ? Int(span) : (length < 200 ? 20 : 40) }

    func isMajor(_ dot: Int) -> Bool {
        switch intervals {
        case 4: true
        case 18: dot.isMultiple(of: 3)
        default: dot.isMultiple(of: 5)
        }
    }

    func x(ofDot dot: Int) -> Double { Self.inset + length * Double(dot) / Double(intervals) }
    func x(of value: Double) -> Double { Self.inset + length * (value - Double(limits.lowerBound)) / span }
    func value(at x: Double) -> Double { Double(limits.lowerBound) + (x - Self.inset) / length * span }

    /// Value under a press at `x`: the current one when the thumb itself is taken.
    func grab(at x: Double, current: Int) -> Double {
        abs(x - self.x(of: Double(current))) < Self.grabRadius ? Double(current) : value(at: x)
    }

    func change(over distance: Double, fine: Bool) -> Double { distance / length * span * (fine ? Self.fineRatio : 1) }

    func whole(_ value: Double) -> Int {
        Int(min(Double(limits.upperBound), max(Double(limits.lowerBound), value.rounded())))
    }
}

/// A sunk track with dots of two sizes and a solid round thumb. Whole values only.
struct ScaleLine: View {
    let value: Int
    let limits: ClosedRange<Int>
    let title: String
    /// The value with its unit, for VoiceOver.
    let spokenValue: String
    let set: (Int) -> Void
    @Environment(\.paint) private var paint
    @Environment(\.isEnabled) private var enabled
    @FocusState private var focused: Bool
    @State private var drag: Drag?

    /// Position before rounding, and how much of the gesture it accounts for: pressing or
    /// releasing Shift halfway then changes the speed without moving the thumb.
    private struct Drag { var position: Double, translation: Double }

    var body: some View {
        GeometryReader { proxy in
            let scale = ScaleGeometry(limits: limits, width: proxy.size.width)
            Canvas { context, size in
                let middle = size.height / 2, thumb = scale.x(of: Double(value))
                drawTrack(in: &context, size: size)
                for dot in 0...scale.intervals {
                    let x = scale.x(ofDot: dot)
                    guard abs(x - thumb) >= 8.5 else { continue }
                    let radius = scale.isMajor(dot) ? 1.9 : 1.1
                    context.fill(Path(ellipseIn: CGRect(x: x - radius, y: middle - radius, width: 2 * radius, height: 2 * radius)),
                                 with: .color(.white.opacity(scale.isMajor(dot) ? 0.79 : 0.43)))
                }
                drawThumb(in: &context, x: thumb, y: middle)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { move($0, on: scale) }
                    .onEnded { _ in drag = nil }
            )
        }
        .frame(height: 30)
        .focusable(enabled)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1) }
        .onKeyPress(.rightArrow) { step(1) }
        // Auto or a refocus may start in the middle of a drag.
        .onChange(of: enabled) { if !enabled { drag = nil } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(spokenValue))
        .accessibilityAdjustableAction { _ = step($0 == .increment ? 1 : -1) }
        .help(Text("Drag to adjust. Hold Shift for fine steps, or use the arrow keys."))
    }

    private func move(_ gesture: DragGesture.Value, on scale: ScaleGeometry) {
        guard enabled else { return }
        focused = true
        var now = drag ?? Drag(position: scale.grab(at: gesture.startLocation.x, current: value), translation: 0)
        now.position += scale.change(over: gesture.translation.width - now.translation, fine: NSEvent.modifierFlags.contains(.shift))
        now.translation = gesture.translation.width
        drag = now
        set(scale.whole(now.position))
    }

    private func step(_ direction: Int) -> KeyPress.Result {
        guard enabled else { return .ignored }
        set(min(limits.upperBound, max(limits.lowerBound, value + direction)))
        return .handled
    }

    // MARK: Drawing

    /// Light comes from above: the lower edge of the hollow catches it.
    private func drawTrack(in context: inout GraphicsContext, size: CGSize) {
        let box = CGRect(x: 2, y: size.height / 2 - 4, width: size.width - 4, height: 8)
        let top = CGPoint(x: 0, y: box.minY), bottom = CGPoint(x: 0, y: box.maxY)
        let lip = Gradient(colors: paint.light ? [.clear, .white] : [.clear, .white.opacity(0.035), .white.opacity(0.145)])
        let hollow = paint.light
            ? Gradient(colors: [Color(white: 0.15), Color(white: 0.25), Color(white: 0.33)])
            : Gradient(stops: [.init(color: .black, location: 0), .init(color: Color(white: 0.006), location: 0.22),
                               .init(color: Color(white: 0.029), location: 0.64), .init(color: Color(white: 0.043), location: 1)])
        context.fill(Path(roundedRect: box.offsetBy(dx: 0, dy: 0.75), cornerRadius: 4), with: .linearGradient(lip, startPoint: top, endPoint: bottom))
        context.fill(Path(roundedRect: box, cornerRadius: 4), with: .linearGradient(hollow, startPoint: top, endPoint: bottom))
    }

    private func drawThumb(in context: inout GraphicsContext, x: Double, y: Double) {
        let pressed = drag != nil
        let size = focused && !pressed && enabled ? 12.0 : 11.0
        let rect = CGRect(x: x - size / 2, y: y - size / 2 + (pressed ? 0.5 : 0), width: size, height: size)
        let disc = Path(ellipseIn: rect)
        guard enabled else { return context.fill(disc, with: .color(paint.fog)) }

        let strength = (paint.light ? 0.41 : 0.88) * (pressed ? 0.52 : 1)
        let centre = CGPoint(x: x, y: rect.midY + (pressed ? 0.5 : 1.45)), radius = size / 2 + 3
        let shadow = Gradient(stops: [.init(color: .black.opacity(strength), location: 0.32),
                                      .init(color: .black.opacity(strength * 0.68), location: 0.56), .init(color: .clear, location: 1)])
        context.fill(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)),
                     with: .radialGradient(shadow, center: centre, startRadius: 0, endRadius: radius))

        let light = paint.light
            ? Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.57), paint.salt, Color(red: 0.89, green: 0.66, blue: 0.10)])
            : Gradient(stops: [.init(color: Color(red: 1, green: 0.995, blue: 0.86), location: 0),
                               .init(color: Color(red: 1, green: 0.983, blue: 0.72), location: 0.18),
                               .init(color: paint.salt, location: 0.55),
                               .init(color: Color(red: 0.94, green: 0.91, blue: 0.56), location: 0.84),
                               .init(color: Color(red: 0.78, green: 0.745, blue: 0.40), location: 1)])
        context.fill(disc, with: .linearGradient(light, startPoint: CGPoint(x: x - 0.8, y: rect.minY), endPoint: CGPoint(x: x + 0.8, y: rect.maxY)))
    }
}
