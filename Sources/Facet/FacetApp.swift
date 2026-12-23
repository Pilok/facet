import SwiftUI

@main
struct FacetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    /// In a `State`, so that opening the list does not rebuild the scene.
    @State private var layout = MenuLayout()

    var body: some Scene {
        MenuBarExtra(isInserted: iconInserted) {
            MenuView(layout: layout).environmentObject(model)
        } label: {
            icon.accessibilityLabel(Text(verbatim: "Facet"))
        }
        .menuBarExtraStyle(.window)
    }

    private var icon: Image {
        model.needsAttention ? Image(systemName: "exclamationmark.triangle") : Image(nsImage: Mark.menuBarImage(dimmed: !model.connected))
    }

    /// SwiftUI writes the same value back on every update: publishing it again would loop for ever.
    private var iconInserted: Binding<Bool> {
        Binding(get: { model.iconVisible }, set: { if $0 != model.iconVisible { model.iconVisible = $0 } })
    }
}
