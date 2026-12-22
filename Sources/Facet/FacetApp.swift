import SwiftUI

@main
struct FacetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra(isInserted: iconInserted) {
            MenuView().environmentObject(model)
        } label: {
            Image(systemName: model.iconName)
                .foregroundStyle(model.connected ? .primary : .secondary)
        }
        .menuBarExtraStyle(.window)
    }

    /// SwiftUI writes the same value back on every update: publishing it again would loop for ever.
    private var iconInserted: Binding<Bool> {
        Binding(get: { model.iconVisible }, set: { if $0 != model.iconVisible { model.iconVisible = $0 } })
    }
}
