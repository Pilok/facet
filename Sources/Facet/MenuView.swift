import FacetCore
import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var model: AppModel
    @State private var naming: NameField?

    private enum NameField { case new, rename }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusLine
            PreviewSection(preview: model.preview, connected: model.connected)
            Divider()
            presetList
            Divider()
            sliders
            Divider()
            if model.isAuto {
                Text("Auto adjusts exposure, brightness and white balance to keep your target. Choose a preset to change settings.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                presetActions.disabled(model.isBusy)
            }
            Divider()
            Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            Button("Quit Facet") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(14)
        .frame(width: 320)
        .background(WindowVisibility { model.menuVisibilityChanged($0) })
    }

    // MARK: Sections

    private var statusLine: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(statusText).font(.callout).lineLimit(2)
            }
            if let notice = model.status.notice {
                HStack(alignment: .top) {
                    Text(notice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { model.dismissNotice() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help(Text("Dismiss"))
                }
            }
        }
    }

    private var presetList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.library.presets, id: \.name) { preset in
                let current = !model.isAuto && preset.name == model.working.name
                row(Text(preset.name), current: current, edited: current && model.isDirty) { model.select(preset.name) }
            }
            if model.hasAutoTarget {
                row(Text("Auto"), current: model.isAuto) { model.selectAuto() }
            }
        }
        .disabled(model.isBusy)
    }

    private func row(_ name: Text, current: Bool, edited: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: "checkmark").opacity(current ? 1 : 0)
                name
                if edited {
                    Text("•").foregroundStyle(.secondary).help(Text("Unsaved changes"))
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.visibleControls, id: \.id) { spec in
                ControlRow(spec: spec)
            }
        }
        .disabled(!model.connected || model.isBusy || model.isAuto)
    }

    @ViewBuilder
    private var presetActions: some View {
        if let field = naming {
            NameEntry(initial: field == .rename ? model.working.name : "") { name in
                if let name {
                    switch field {
                    case .new: model.newPreset(named: name)
                    case .rename: model.rename(to: name)
                    }
                }
                naming = nil
            }
        } else {
            Button("Save to “\(model.working.name)”") { model.saveToCurrent() }
                .disabled(!model.isDirty)
            HStack {
                Button("New…") { naming = .new }
                Button("Rename…") { naming = .rename }
                Button("Delete") { model.deleteCurrent() }
                    .disabled(model.library.presets.count < 2)
            }
            AutoTargetButton(preview: model.preview)
        }
    }

    // MARK: Status

    private var statusColor: Color {
        if model.isBusy { return .blue }
        switch model.status.camera {
        case .ok: return .green
        case .notConnected: return .gray
        case .mismatch, .composerRunning: return .orange
        }
    }

    private var statusText: String {
        if model.status.isRefocusing { return String(localized: "Refocusing…") }
        if model.isMeasuring { return String(localized: "Measuring your face…") }
        switch model.status.camera {
        case .notConnected: return String(localized: "Opal C1 not connected")
        case .ok: return String(localized: "Opal C1: \(model.currentName)")
        case .mismatch: return String(localized: "Some settings did not stick. Choose the preset again.")
        case .composerRunning: return String(localized: "Opal Composer is running and overrides these settings. Quit it to use Facet.")
        }
    }
}

/// Its own view, because it follows the preview's state, which `AppModel` does not publish.
private struct AutoTargetButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var preview: PreviewModel

    var body: some View {
        Button("Use this look as the Auto target") { model.captureAutoTarget() }
            .disabled(!model.connected || preview.state != .live || model.status.camera == .composerRunning)
            .help(Text("Auto then keeps your face as bright and as warm as it is now."))
    }
}

/// One slider, shown in user units (EV, K, saturation offset), written in raw units.
private struct ControlRow: View {
    @EnvironmentObject private var model: AppModel
    let spec: ControlSpec

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                if spec.id == .focus {
                    Toggle("Autofocus", isOn: Binding(get: { model.autofocus }, set: { model.setAutofocus($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                if !cameraDecides {
                    Text(valueText).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if !cameraDecides {
                // No `step`: it draws one tick per value, a solid bar on wide ranges.
                // The binding rounds to whole values.
                Slider(value: binding, in: displayRange)
                    .controlSize(.small)
                if spec.id == .focus {
                    Button("Refocus") { model.refocus() }
                        .controlSize(.small)
                        .disabled(model.status.isRefocusing)
                }
            }
        }
    }

    /// Autofocus on: a fixed position would be refused by the camera.
    private var cameraDecides: Bool { spec.id == .focus && model.autofocus }

    private var raw: Int { model.value(spec.id) }

    private var title: LocalizedStringKey {
        switch spec.id {
        case .exposure: "Exposure"
        case .brightness: "Brightness"
        case .contrast: "Contrast"
        case .saturation: "Saturation"
        case .sharpness: "Sharpness"
        case .whiteBalance: "White balance"
        case .focus: "Focus"
        case .powerLine, .whiteBalanceAuto, .focusAuto: ""
        }
    }

    private var displayRange: ClosedRange<Double> {
        switch spec.id {
        case .exposure:
            Double(Conversions.ev(fromExposure: spec.range.upperBound))...Double(Conversions.ev(fromExposure: spec.range.lowerBound))
        case .saturation:
            Double(Conversions.offset(fromRaw: spec.range.lowerBound))...Double(Conversions.offset(fromRaw: spec.range.upperBound))
        default:
            Double(spec.range.lowerBound)...Double(spec.range.upperBound)
        }
    }

    private var displayValue: Int {
        switch spec.id {
        case .exposure: Conversions.ev(fromExposure: raw)
        case .saturation: Conversions.offset(fromRaw: raw)
        default: raw
        }
    }

    private var valueText: String {
        switch spec.id {
        case .exposure: String(format: "%+d EV", displayValue)
        case .saturation: String(format: "%+d", displayValue)
        case .whiteBalance: "\(displayValue) K"
        default: "\(displayValue)"
        }
    }

    private var binding: Binding<Double> {
        Binding(
            get: { Double(displayValue) },
            set: { newValue in
                let shown = Int(newValue.rounded())
                let raw: Int = switch spec.id {
                case .exposure: Conversions.exposure(fromEV: shown)
                case .saturation: Conversions.raw(fromOffset: shown)
                default: shown
                }
                model.set(spec.id, raw: raw)
            }
        )
    }
}

/// Inline name field for New… and Rename…. Calls back with nil on cancel.
private struct NameEntry: View {
    let initial: String
    let done: (String?) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            TextField("Preset name", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { done(text) }
            Button("OK") { done(text) }.keyboardShortcut(.defaultAction)
            Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction)
        }
        .onAppear { text = initial; focused = true }
    }
}
