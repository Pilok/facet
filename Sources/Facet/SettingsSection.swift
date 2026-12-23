import FacetCore
import SwiftUI

/// A camera setting in the units the user reads (EV, K, offset from neutral), written in raw units.
struct ControlDisplay: Identifiable {
    /// Order on screen. The order of `DeviceProfile` is the camera's: it matters for writes only.
    private static let order: [ControlID] = [.exposure, .brightness, .contrast, .whiteBalance, .saturation, .sharpness, .focus]

    let spec: ControlSpec
    var id: ControlID { spec.id }

    static func all(from specs: [ControlSpec]) -> [ControlDisplay] {
        order.compactMap { id in specs.first { $0.id == id }.map(ControlDisplay.init) }
    }

    func shown(_ raw: Int) -> Int {
        switch id {
        case .exposure: Conversions.ev(fromExposure: raw)
        case .saturation: Conversions.offset(fromRaw: raw)
        default: raw
        }
    }

    func raw(_ shown: Int) -> Int {
        switch id {
        case .exposure: Conversions.exposure(fromEV: shown)
        case .saturation: Conversions.raw(fromOffset: shown)
        default: shown
        }
    }

    var limits: ClosedRange<Int> {
        let ends = [shown(spec.range.lowerBound), shown(spec.range.upperBound)]
        return ends.min()!...ends.max()!
    }

    /// With a true minus sign, as wide as the plus.
    func text(_ raw: Int) -> String {
        let value = shown(raw), isSigned = id == .exposure || id == .saturation
        let number = (value < 0 ? "−" : value > 0 && isSigned ? "+" : "") + String(abs(value))
        switch id {
        case .exposure: return number + " EV"
        case .whiteBalance: return number + " K"
        default: return number
        }
    }

    var title: String {
        switch id {
        case .exposure: String(localized: "Exposure")
        case .brightness: String(localized: "Brightness")
        case .contrast: String(localized: "Contrast")
        case .saturation: String(localized: "Saturation")
        case .sharpness: String(localized: "Sharpness")
        case .whiteBalance: String(localized: "Temperature")
        case .focus: String(localized: "Position")
        case .powerLine, .whiteBalanceAuto, .focusAuto: id.rawValue
        }
    }

    /// The focus tool also holds the Autofocus switch.
    var toolTitle: String { id == .focus ? String(localized: "Focus") : title }

    var glyph: Glyph.Name {
        switch id {
        case .exposure: .exposure
        case .brightness: .brightness
        case .contrast: .contrast
        case .saturation: .saturation
        case .sharpness: .sharpness
        case .whiteBalance: .temperature
        case .focus, .powerLine, .whiteBalanceAuto, .focusAuto: .focus
        }
    }
}

/// One setting at a time under a row of tools, or all of them in a list.
struct SettingsSection: View {
    private enum Height {
        static let tools = 50.0, caption = 34.0, scale = 30.0
        static let row = 36.0, autofocus = 38.0, autofocusGap = 7.0, ruleGap = 5.0
    }

    @EnvironmentObject private var model: AppModel
    @ObservedObject var layout: MenuLayout
    let hasImage: Bool
    @Environment(\.paint) private var paint
    @State private var hovered: ControlID?

    var body: some View {
        VStack(spacing: 0) {
            ExpandingTools(travel: layout.tools, showsList: layout.showsList, compactHeight: compactHeight, listHeight: listHeight,
                           compact: compact, list: list)
            if model.isAuto {
                Label("Auto adjusts light and white balance. Click Auto to take over again.", systemImage: "lock.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(paint.fog)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 7)
            }
        }
    }

    private var controls: [ControlDisplay] { ControlDisplay.all(from: model.visibleControls) }

    // The heights are known before drawing, so that the move between the two starts and ends right.
    private var compactHeight: Double {
        guard layout.selected == .focus else { return Height.tools + Height.caption + Height.scale }
        return Height.tools + Height.autofocusGap + Height.autofocus + (model.autofocus ? 0 : Height.caption + Height.scale)
    }

    private var listHeight: Double {
        let rows = controls.count - (model.autofocus ? 1 : 0)
        return 2 * Rule.height + 3 * Height.ruleGap + Double(rows) * Height.row + Height.autofocus
    }

    // MARK: One setting

    private var compact: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(controls) { control in
                    if control.id != controls.first?.id { Spacer(minLength: 0) }
                    tool(control)
                }
            }
            .padding(.vertical, 6)
            if layout.selected == .focus { autofocusRow(withIcon: false).padding(.top, Height.autofocusGap) }
            if let control = controls.first(where: { $0.id == layout.selected }), control.id != .focus || !model.autofocus {
                HStack {
                    Text(control.title).font(.system(size: 14))
                    Spacer()
                    if model.isAuto { Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(paint.fog) }
                    Text(text(control)).font(.system(size: 14, weight: .medium)).monospacedDigit()
                        .foregroundStyle(model.canAdjust ? paint.value : paint.ink)
                }
                .frame(height: 19).padding(.top, 11).padding(.bottom, 4)
                scale(control)
            }
        }
    }

    private func tool(_ control: ControlDisplay) -> some View {
        let isSelected = layout.selected == control.id
        let value = control.id == .focus && model.autofocus ? String(localized: "Auto") : text(control)
        return Button { layout.selected = control.id } label: {
            Glyph(control.glyph).frame(width: 22, height: 22)
                .foregroundStyle(isSelected ? Paint.carbon : paint.fog)
                .frame(width: 38, height: 38)
                .background {
                    Surface(shape: Circle(), color: isSelected ? paint.salt : paint.ink.opacity(hovered == control.id ? 0.14 : 0), raised: isSelected)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? control.id : nil }
        .accessibilityLabel(Text(control.toolTitle))
        .accessibilityValue(Text(value))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(Text(verbatim: control.toolTitle + "  " + value))
    }

    // MARK: All settings

    private var list: some View {
        VStack(spacing: 0) {
            Rule().padding(.bottom, Height.ruleGap)
            ForEach(controls.filter { $0.id != .focus }) { row($0) }
            Rule().padding(.vertical, Height.ruleGap)
            autofocusRow(withIcon: true)
            if !model.autofocus, let focus = controls.first(where: { $0.id == .focus }) { row(focus) }
        }
    }

    private func row(_ control: ControlDisplay) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Glyph(control.glyph).frame(width: 19, height: 19).foregroundStyle(paint.fog)
                    // Under the Autofocus row, which already has it.
                    .opacity(control.id == .focus ? 0 : 1)
                Text(control.title).font(.system(size: 13)).fixedSize()
            }
            .frame(width: 114, alignment: .leading)
            scale(control)
            Text(text(control)).font(.system(size: 13, weight: .medium)).monospacedDigit()
                .foregroundStyle(model.canAdjust ? paint.value : paint.fog)
                .fixedSize().frame(width: 56, alignment: .trailing)
        }
        .frame(height: Height.row)
    }

    // MARK: Parts

    private func autofocusRow(withIcon: Bool) -> some View {
        HStack(spacing: 8) {
            if withIcon { Glyph(.focus).frame(width: 19, height: 19).foregroundStyle(paint.fog) }
            Text("Autofocus").font(.system(size: 13))
            Spacer()
            if !model.autofocus {
                Button("Refocus") { model.refocus() }.buttonStyle(ActionStyle()).disabled(!hasImage)
            }
            Toggle("Autofocus", isOn: Binding(get: { model.autofocus }, set: { model.setAutofocus($0) }))
                .labelsHidden()
                .toggleStyle(FocusSwitch())
        }
        .frame(height: Height.autofocus)
        .disabled(!model.canAdjust)
    }

    private func scale(_ control: ControlDisplay) -> some View {
        ScaleLine(value: control.shown(model.value(control.id)), limits: control.limits, title: control.title, spokenValue: text(control)) {
            model.set(control.id, raw: control.raw($0))
        }
        .disabled(!model.canAdjust)
        // A new scale for each setting, so that a drag never carries over.
        .id(control.id)
    }

    private func text(_ control: ControlDisplay) -> String { control.text(model.value(control.id)) }
}
