import NudgeUI
import SwiftUI

/// Friends' and Coming up's page (spec 009): the soft page, and the bottom condensing while the list scrolls
/// down. The bar above it is `ListTabsHeader`, one for every list tab, which frosts over with this list's scroll. Room
/// is kept at the bottom for the frame's bottom, which the list runs under.
struct ListPage<Pinned: View, Content: View>: View {
    let tab: TabBar.Tab
    let toTop: Int
    let pinned: Pinned
    let content: Content
    @Environment(ChromeState.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// This page is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    /// How far the list has scrolled.
    @State private var scrolled: CGFloat = 0
    @State private var rule = CondenseRule()
    @State private var position = ScrollPosition()

    /// - Parameters:
    ///   - tab: the page's tab.
    ///   - toTop: each new value takes the list back to its top (a note just written is there).
    ///   - pinned: over the top of the list, under the bar (Friends' done pill).
    init(
        tab: TabBar.Tab, toTop: Int = 0, @ViewBuilder pinned: () -> Pinned = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.tab = tab
        self.toTop = toTop
        self.pinned = pinned()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                content
            }
            .padding(.horizontal, NudgeChrome.headerSide)
        }
        .scrollPosition($position)
        .onChange(of: toTop) { position.scrollTo(edge: .top) }
        .contentMargins(.bottom, NudgeChrome.bottomHeight + NudgeSpace.xxl, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .fadesUnderBottomBar()
        .scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .top) { pinned }
        .onScrollGeometryChange(for: CGFloat.self) {
            $0.contentOffset.y + $0.contentInsets.top
        } action: { _, offset in
            scrolled = offset
            // A hidden list records its scroll too (it moves when it reads again), for the header to collapse by on
            // coming back to it.
            chrome.listScroll[tab] = offset
            // Only the page showing condenses the bottom (a hidden list moves when it reads again and gets shorter).
            guard shown else { return }
            let condensed = rule.scrolled(to: offset)
            if chrome.condensed != condensed {
                withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.condensed = condensed }
            }
        }
        // The circle brought the tabs back: the rule starts again from here. So it does on coming back to this tab,
        // whose tabs always show at first.
        .onChange(of: chrome.condensed) { _, condensed in
            if !condensed && rule.condensed { rule.expanded(at: scrolled) }
        }
        .onChange(of: shown) { _, shown in if shown { rule.expanded(at: scrolled) } }
        .nudgeSoftPage()
    }
}

/// The filters at the top of a list. `chrome` keeps their height, so a pill rests under them.
struct ListFilters<Chips: View>: View {
    let tab: TabBar.Tab
    @ViewBuilder let chips: Chips
    @Environment(ChromeState.self) private var chrome

    var body: some View {
        HStack(spacing: NudgeSpace.s) { chips }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                chrome.filtersHeight[tab] = $0
            }
    }
}

/// The one header over Friends, Coming up and Notes (spec 009), in their `safeAreaBar`. One bar for every list tab, so
/// going between them the menu stays put and only the name changes, in the same frame as the page. It frosts over with
/// the list showing. While Today shows (it has its own header) it's hidden, and at rest with nothing of a list's own (no
/// frost or Add a friend), so it comes in from that, never from the last list's (from /code-review).
struct ListTabsHeader: View {
    let chrome: ChromeState
    let onMenu: () -> Void
    /// Friends' Add a friend, at the right of the bar on Friends only.
    let onAddFriend: () -> Void
    @Environment(LastUpdated.self) private var lastUpdated: LastUpdated?

    var body: some View {
        let tab = chrome.listTab
        let shown = chrome.tab != .today
        let collapse = shown ? HeaderCollapse.progress(scrolled: chrome.listScroll[tab] ?? 0) : 0
        PageHeaderBar(
            title: tab.rawValue, collapse: collapse, offline: lastUpdated?.line(for: tab), onMenu: onMenu
        ) {
            if shown && tab == .friends {
                Chip(systemImage: "person.badge.plus", label: "Add a friend", action: onAddFriend)
                    // In and out with the page, not on the tab bar's spring.
                    .transition(.identity)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            chrome.listHeaderHeight = $0
        }
        // On a tab change the name and the frost come in with the page, not on the tab bar's spring.
        .animation(nil, value: tab)
        .animation(nil, value: collapse)
        .animation(nil) { $0.opacity(shown ? 1 : 0) }
        .allowsHitTesting(shown)
        .accessibilityHidden(true, isEnabled: !shown)
    }
}
