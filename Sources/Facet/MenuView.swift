import FacetCore
import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var layout: MenuLayout
    @State private var room = WindowVisibility.room(on: nil)
    /// A copy, because `PreviewModel` also publishes its histogram ten times a second: watching
    /// it here would redraw the whole menu each time.
    @State private var preview: PreviewModel.State = .off

    var body: some View {
        let paint = Paint(light: layout.light)
        FittedPanel(limit: room) {
            VStack(spacing: 0) {
                if layout.showsAbout { AboutView(layout: layout).inset() } else { menu }
            }
            .padding(.horizontal, MenuMetrics.margin)
            .padding(.bottom, 12)
            .frame(width: MenuMetrics.width)
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 14))
        .foregroundStyle(paint.ink)
        .tint(paint.value)
        .background(WindowVisibility(light: layout.light, onRoom: { if $0 != room { room = $0 } }, onChange: visibilityChanged))
        // Larger than the menu: the window may be a little taller for an image or two.
        .background(paint.paper.padding(-400))
        .environment(\.colorScheme, layout.light ? .light : .dark)
        .onReceive(model.preview.$state) { preview = $0 }
    }

    @ViewBuilder private var menu: some View {
        MenuHeader(layout: layout, canCapture: canCapture).frame(height: 50).inset()
        PreviewSection(preview: model.preview, layout: layout, connected: model.connected, hasSeenCamera: model.hasSeenCamera)
        CameraAlert()
        Rule().inset()
        PresetRow(layout: layout, canCapture: canCapture).frame(height: 52).inset()
        if model.connected { SettingsSection(layout: layout, hasImage: preview == .live).inset() }
        MenuNotices().inset()
        PresetFooter(layout: layout).inset()
    }

    private func visibilityChanged(_ visible: Bool) {
        if !visible { layout.menuClosed() }
        model.menuVisibilityChanged(visible)
    }

    private var canCapture: Bool { model.canAdjust && preview == .live }
}

extension AppModel {
    /// Whether the settings may change now. Otherwise a control could write in the middle of another
    /// camera operation, or fight with Auto or the vendor app.
    var canAdjust: Bool { connected && !isBusy && !isAuto && status.camera != .composerRunning }
}

extension View {
    /// Text and controls, a little further in than the image.
    func inset() -> some View { padding(.horizontal, MenuMetrics.inset) }
}

struct Rule: View {
    static let height = 0.75
    @Environment(\.paint) private var paint

    var body: some View { Rectangle().fill(paint.rule).frame(height: Self.height) }
}

// MARK: Header

private struct MenuHeader: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var layout: MenuLayout
    let canCapture: Bool
    @Environment(\.paint) private var paint

    var body: some View {
        HStack(spacing: 9) {
            Mark().frame(width: 24, height: 19)
            Text(verbatim: "Facet").font(.system(size: 20, weight: .semibold)).tracking(-0.88)
            Spacer()
            Text(verbatim: model.profile.name).font(.system(size: 14, weight: .medium)).tracking(-0.2).foregroundStyle(paint.device)
            options
        }
    }

    private var options: some View {
        Menu {
            Toggle("Show all settings", isOn: Binding(get: { layout.showsList }, set: { if $0 != layout.showsList { layout.toggleList() } }))
                .disabled(!model.connected)
            Button("Set the Auto target") { model.captureAutoTarget() }
                .disabled(!canCapture)
                .help(Text("Auto then keeps your face as bright and as warm as it is now."))
            Divider()
            Picker("Flicker filter", selection: Binding(get: { model.powerLine }, set: { model.setPowerLine($0) })) {
                Text(verbatim: "50 Hz").tag(PowerLine.hz50)
                Text(verbatim: "60 Hz").tag(PowerLine.hz60)
            }
            .help(Text("The frequency of the mains where you are, to keep artificial light from flickering."))
            Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            Divider()
            Button("About Facet") { layout.showsAbout = true }
            Button("Quit Facet") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Mark(style: .grid).frame(width: 19, height: 15).frame(width: 26, height: 30).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .padding(.leading, 4)
        .accessibilityLabel(Text("Facet options"))
        .help(Text("Facet options"))
    }
}

// MARK: Messages

/// What is wrong with the camera's settings, and the way out. Stays until it is solved.
private struct CameraAlert: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.paint) private var paint

    var body: some View {
        if let text {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)).accessibilityHidden(true)
                Text(text).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if model.status.camera != .composerRunning {
                    // Keeps the changes in progress. The alert only leaves once the camera has taken them.
                    Button("Reapply") { model.applyWorking(.presetChange) }.buttonStyle(ActionStyle()).disabled(model.isBusy)
                }
            }
            .foregroundStyle(paint.signal)
            .inset()
            .padding(.top, 2).padding(.bottom, 12)
        }
    }

    private var text: LocalizedStringKey? {
        guard model.connected else { return nil }
        switch model.status.camera {
        case .composerRunning: return "Quit Opal Composer to use Facet."
        case .mismatch: return "The C1 refused a setting."
        case .notConnected: return model.isUnreachable ? "The C1 is not responding." : nil
        case .ok: return nil
        }
    }
}

/// The operation in progress, and the last message until it is dismissed.
private struct MenuNotices: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.paint) private var paint

    var body: some View {
        if let progress {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(progress)
                Spacer(minLength: 0)
            }
            .padding(.top, 8).padding(.bottom, 12)
        }
        if let notice = model.status.notice {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: model.noticeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                    .font(.system(size: 13)).accessibilityHidden(true)
                Text(notice).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { model.dismissNotice() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Dismiss"))
                    .help(Text("Dismiss"))
            }
            .foregroundStyle(model.noticeIsError ? paint.signal : paint.ink)
            .padding(.top, 8).padding(.bottom, 12)
        }
    }

    private var progress: LocalizedStringKey? {
        if model.status.isRefocusing { return "Refocusing…" }
        return model.isMeasuring ? "Measuring your face…" : nil
    }
}
