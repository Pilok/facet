import FacetCore
import SwiftUI

/// What the menu shows and how, apart from the camera and the presets: nothing here ever
/// reaches `AppModel`. Lives as long as the app, so the menu reopens as it was left.
@MainActor
final class MenuLayout: ObservableObject {
    enum Prompt: Hashable {
        case new, rename, delete
        /// Another preset was chosen, or Auto when there is no name, with unsaved changes.
        case leave(for: String?)

        var asksName: Bool { self == .new || self == .rename }
    }

    /// Not offered in the menu: the light look is not finished. Only the tools set it.
    @Published var light = false
    /// The About page, in place of the whole menu, until it is closed or the menu is.
    @Published var showsAbout = false
    /// The setting shown when the list is closed.
    @Published var selected: ControlID = .exposure
    @Published private(set) var showsList = false
    @Published private(set) var showsGraph = false
    /// The question asked at the bottom of the menu, and the name typed there.
    @Published private(set) var prompt: Prompt?
    @Published var name = ""

    let tools = Travel(duration: Motion.toolsDuration)
    let graph = Travel(duration: Motion.graphDuration)

    func toggleList() {
        showsList.toggle()
        tools.move(to: showsList)
    }

    func toggleGraph() {
        showsGraph.toggle()
        graph.move(to: showsGraph)
    }

    func ask(_ prompt: Prompt, name: String = "") {
        self.name = name
        self.prompt = prompt
    }

    func endPrompt() { prompt = nil }

    func menuClosed() {
        tools.finish()
        graph.finish()
        showsAbout = false
    }
}
