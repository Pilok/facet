import FacetCore
import SwiftUI

/// The preset in use, the way to Auto, and the switch between one setting and all of them.
struct PresetRow: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var layout: MenuLayout
    let canCapture: Bool
    @Environment(\.paint) private var paint
    @State private var listHovered = false

    var body: some View {
        HStack(spacing: 9) {
            Glyph(.preset).frame(width: 18, height: 18).foregroundStyle(paint.fog)
            presetMenu
            Spacer(minLength: 6)
            if model.hasAutoTarget { autoButton } else { targetButton }
            if model.connected {
                Rectangle().fill(paint.rule).frame(width: 1, height: 19).padding(.horizontal, 2)
                listButton
            }
        }
    }

    // MARK: Presets

    private var presetMenu: some View {
        Menu {
            ForEach(model.library.presets, id: \.name) { preset in
                choice(Text(preset.name), current: !model.isAuto && preset.name == model.working.name) { leave(for: preset.name) }
            }
            if model.hasAutoTarget {
                Divider()
                choice(Text("Auto"), current: model.isAuto) { leave(for: nil) }
            }
            if !model.isAuto {
                Divider()
                Button("Save current settings") { model.saveToCurrent() }
                    .keyboardShortcut("s")
                    .disabled(!model.isDirty || layout.prompt != nil)
                Button("New preset…") { layout.ask(.new) }
                Button("Rename…") { layout.ask(.rename, name: model.working.name) }
                Button("Delete…") { layout.ask(.delete) }.disabled(model.library.presets.count < 2)
            }
        } label: {
            HStack(spacing: 6) {
                name.font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.tail)
                if model.isDirty {
                    Circle().fill(paint.value).frame(width: 5, height: 5).accessibilityLabel(Text("Unsaved changes"))
                }
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(paint.fog)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .disabled(model.isBusy)
        .help(name)
    }

    private var name: Text { model.isAuto ? Text("Auto target") : Text(model.working.name) }

    private func choice(_ name: Text, current: Bool, action: @escaping () -> Void) -> some View {
        // A toggle, for the system's own check mark.
        Toggle(isOn: Binding(get: { current }, set: { _ in layout.endPrompt(); action() })) { name }
    }

    /// To a preset, or to Auto without a name. Both replace every setting: unsaved changes would be lost.
    private func leave(for preset: String?) {
        if model.isDirty { layout.ask(.leave(for: preset)) } else { model.use(preset) }
    }

    // MARK: Auto

    private var autoButton: some View {
        Button {
            layout.endPrompt()
            if model.isAuto { model.select(model.library.lastUsed) } else { leave(for: nil) }
        } label: {
            HStack(spacing: 5) {
                Glyph(.auto).frame(width: 19, height: 19)
                Text("Auto").font(.system(size: 14, weight: .medium))
            }
            .padding(.horizontal, 12)
            .frame(height: 29)
            .foregroundStyle(model.isAuto ? Paint.carbon : paint.ink)
            .background { Surface(shape: Capsule(), color: model.isAuto ? paint.salt : paint.neutral, neutral: !model.isAuto) }
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(model.isBusy)
        .accessibilityAddTraits(model.isAuto ? .isSelected : [])
        .help(model.isAuto ? Text("Go back to your preset") : Text("Keep the image close to the Auto target"))
    }

    private var targetButton: some View {
        Button("Create the Auto target") { model.captureAutoTarget() }
            .buttonStyle(ActionStyle())
            .disabled(!canCapture)
            .help(Text("Auto then keeps your face as bright and as warm as it is now."))
    }

    // MARK: List

    private var listButton: some View {
        Button { layout.toggleList() } label: {
            Glyph(.list).frame(width: 20, height: 20)
                .foregroundStyle(layout.showsList ? Paint.carbon : paint.fog)
                .frame(width: 31, height: 31)
                .background {
                    Surface(shape: Circle(), color: layout.showsList ? paint.salt : paint.ink.opacity(listHovered ? 0.14 : 0), raised: layout.showsList)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { listHovered = $0 }
        .accessibilityLabel(Text("All settings"))
        .accessibilityAddTraits(layout.showsList ? .isSelected : [])
        .help(layout.showsList ? Text("Back to one setting") : Text("Show all settings"))
    }
}

/// Under the settings: a question about the preset, else what to do with unsaved changes.
struct PresetFooter: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var layout: MenuLayout

    var body: some View {
        Group {
            if let prompt = layout.prompt, !model.isAuto {
                PresetPrompt(layout: layout, prompt: prompt).id(prompt)
            } else if model.isDirty {
                VStack(spacing: 0) {
                    Rule().padding(.top, 5)
                    HStack {
                        Button("Cancel") { model.select(model.working.name) }.buttonStyle(ActionStyle(role: .secondary))
                        Spacer()
                        // The shortcut has no effect when only the item of the preset menu carries it.
                        Button("Save") { model.saveToCurrent() }.buttonStyle(ActionStyle()).keyboardShortcut("s")
                    }
                    .padding(.top, 11).padding(.bottom, 5)
                }
            }
        }
        .disabled(model.isBusy)
    }
}

/// Asks for a name, or to confirm a loss. A refused name keeps the field open, with the reason above it.
private struct PresetPrompt: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var layout: MenuLayout
    let prompt: MenuLayout.Prompt
    /// The notice on screen is about this name: it leaves with it.
    @State private var wasRefused = false
    @FocusState private var focused: Bool
    @Environment(\.paint) private var paint

    var body: some View {
        HStack(spacing: 6) {
            switch prompt {
            case .delete:
                Text("Delete “\(model.working.name)”?").foregroundStyle(paint.signal).lineLimit(2)
            case .leave:
                Text("Save first?").foregroundStyle(paint.ink)
            case .new, .rename:
                TextField("Preset name", text: $layout.name)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(confirm)
                    .onChange(of: layout.name) { forgetRefusal() }
            }
            Spacer(minLength: 0)
            Button("Cancel", action: cancel)
                .buttonStyle(ActionStyle(role: .secondary))
                .keyboardShortcut(.cancelAction)
            if case .leave(let preset) = prompt {
                Button("No") { leave(for: preset) }.buttonStyle(ActionStyle(role: .secondary))
            }
            Button(action: confirm) { confirmLabel }
                .buttonStyle(ActionStyle(role: prompt == .delete ? .destructive : .primary))
        }
        .padding(.vertical, 6)
        // In the text field, Escape would close the whole menu before reaching Cancel.
        .onExitCommand(perform: cancel)
        .task {
            // SwiftUI drops the first request now and then: ask until the field has the keyboard, for a second at most.
            var tries = 0
            while prompt.asksName, !focused, tries < 20, !Task.isCancelled {
                focused = true
                tries += 1
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private var confirmLabel: Text {
        switch prompt {
        case .new: Text("Create")
        case .rename: Text("Rename")
        case .delete: Text("Delete")
        case .leave: Text("Save")
        }
    }

    private func confirm() {
        guard layout.prompt == prompt else { return }
        let done = switch prompt {
        case .new: model.newPreset(named: layout.name)
        case .rename: model.rename(to: layout.name)
        case .delete: model.deleteCurrent()
        case .leave: model.saveToCurrent()
        }
        guard done else { wasRefused = true; return }
        if case .leave(let preset) = prompt { leave(for: preset) } else { cancel() }
    }

    private func leave(for preset: String?) {
        cancel()
        model.use(preset)
    }

    private func cancel() {
        forgetRefusal()
        layout.endPrompt()
    }

    private func forgetRefusal() {
        if wasRefused { model.dismissNotice() }
        wasRefused = false
    }
}

private extension AppModel {
    /// Auto when there is no name.
    func use(_ preset: String?) {
        if let preset { select(preset) } else { selectAuto() }
    }
}
