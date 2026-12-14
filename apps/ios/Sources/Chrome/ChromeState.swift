import NudgeUI
import SwiftUI

/// The app's frame around the tabs (spec 009): which tab shows, the drawer, the box and search docked on the keyboard,
/// and whether a list has condensed the bottom. One for the app, kept by `HomeView`, so the tabs, the drawer and the
/// bottom never restart on a tab change.
@MainActor @Observable final class ChromeState {
    private(set) var tab = TabBar.Tab.today
    var drawerOpen = false
    /// The box docked on the keyboard (typing to Nudge) is open.
    var boxOpen = false
    /// What's typed in the box; kept while it's closed.
    var draft = ""
    var searchOpen = false
    /// What's typed in search. It filters the tab that's showing and clears when you leave it.
    var searchText = ""
    /// Scrolled down a list: the tabs shrink to one circle beside the orb and search.
    var condensed = false

    /// The tab shown, as a binding for `TabBar`. Notes comes with its feature, so its tab doesn't move yet.
    var tabBinding: Binding<TabBar.Tab> {
        Binding {
            self.tab
        } set: {
            self.select($0)
        }
    }

    func select(_ next: TabBar.Tab) {
        guard next != tab, next != .notes else { return }
        closeSearch()
        boxOpen = false
        condensed = false
        tab = next
    }

    func closeSearch() {
        searchOpen = false
        searchText = ""
    }
}
