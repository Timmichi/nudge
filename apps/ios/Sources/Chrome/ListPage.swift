import NudgeUI
import SwiftUI

/// Friends' and Coming up's page (spec 009): the soft page, the big title as the list's first line, and the bottom
/// condensing while the list scrolls down. The bar above it is `ListTabsHeader`, one for every list tab, which
/// collapses with this list's scroll. Room is kept at the bottom for the frame's bottom, which the list runs under.
struct ListPage<Pinned: View, Content: View>: View {
    let tab: TabBar.Tab
    let pinned: Pinned
    let content: Content
    @Environment(ChromeState.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// This page is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    /// How far the list has scrolled.
    @State private var scrolled: CGFloat = 0
    @State private var rule = CondenseRule()

    /// - Parameters:
    ///   - tab: the page's tab, which its scroll is kept under for the header.
    ///   - pinned: over the top of the list, under the bar (Friends' done pill).
    init(
        tab: TabBar.Tab, @ViewBuilder pinned: () -> Pinned = { EmptyView() }, @ViewBuilder content: () -> Content
    ) {
        self.tab = tab
        self.pinned = pinned()
        self.content = content()
    }

    var body: some View {
        let collapse = HeaderCollapse.progress(scrolled: scrolled)
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                // Every list page's title says the list tab showing, the hidden page's too. So on a tab change both
                // titles roll to the new name in the tab's spring, in step with the header's small line: the page
                // fading out and the page fading in show one rolling title (spec 009). A hidden page is hidden from
                // VoiceOver, so only the title showing is read.
                PageTitle(chrome.listTab.rawValue, collapse: collapse)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                content
            }
            .padding(.horizontal, NudgeChrome.headerSide)
        }
        .contentMargins(.bottom, NudgeChrome.bottomHeight + NudgeSpace.xxl, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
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

/// The one header over Friends, Coming up and Notes (spec 009), in their `safeAreaBar`. One bar for every list tab, so
/// going between them the menu stays put, the small line rolls over to the next tab's letter by letter (with Reduce
/// Motion it crossfades), and the bar's one-line title changes in place, as in the motion prototype. It collapses with
/// the list showing. While Today shows (it has its own header) it's hidden, keeping the last list's words.
struct ListTabsHeader: View {
    let chrome: ChromeState
    /// Each list tab's small line ("27 friends · 3 need you").
    let line: (TabBar.Tab) -> String
    let onMenu: () -> Void
    /// Friends' Add a friend, at the right of the bar on Friends only.
    let onAddFriend: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tab = chrome.listTab
        let shown = chrome.tab != .today
        PageHeaderBar(
            line: line(tab), title: tab.rawValue,
            collapse: HeaderCollapse.progress(scrolled: chrome.listScroll[tab] ?? 0), onMenu: onMenu
        ) {
            if tab == .friends {
                Chip(systemImage: "person.badge.plus", label: "Add a friend", action: onAddFriend)
            }
        }
        .contentTransition(reduceMotion ? .opacity : .numericText())
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
    }
}
