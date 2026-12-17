import SwiftUI

@main
struct FacetApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView().environmentObject(model)
        } label: {
            Image(systemName: model.iconName)
                .foregroundStyle(model.connected ? .primary : .secondary)
        }
        .menuBarExtraStyle(.window)
    }
}
