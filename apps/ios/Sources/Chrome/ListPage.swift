import NudgeUI
import SwiftUI

/// Friends' and Coming up's page (spec 009): the soft page, the big title as the list's first line, the header bar
/// that takes the title as the list scrolls, and the bottom condensing while the list scrolls down. Room is kept at
/// the bottom for the frame's bottom, which the list runs under.
struct ListPage<Trailing: View, Pinned: View, Content: View>: View {
    let line: String
    let title: String
    let onMenu: () -> Void
    let trailing: Trailing
    let pinned: Pinned
    let content: Content
    @Environment(ChromeState.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the list has scrolled.
    @State private var scrolled: CGFloat = 0
    @State private var rule = CondenseRule()

    /// - Parameters:
    ///   - line: the small line beside the menu ("14 friends").
    ///   - trailing: at the right of the bar (Friends' Add a friend).
    ///   - pinned: over the top of the list, under the bar (Friends' done pill).
    init(
        line: String, title: String, onMenu: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }, @ViewBuilder pinned: () -> Pinned = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.line = line
        self.title = title
        self.onMenu = onMenu
        self.trailing = trailing()
        self.pinned = pinned()
        self.content = content()
    }

    var body: some View {
        let collapse = HeaderCollapse.progress(scrolled: scrolled)
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                PageTitle(title, collapse: collapse)
                content
            }
            .padding(.horizontal, NudgeChrome.headerSide)
        }
        .contentMargins(.bottom, NudgeChrome.bottomHeight + NudgeSpace.xxl, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .top) { pinned }
        .safeAreaBar(edge: .top) {
            PageHeaderBar(line: line, title: title, collapse: collapse, onMenu: onMenu) { trailing }
        }
        .onScrollGeometryChange(for: CGFloat.self) {
            $0.contentOffset.y + $0.contentInsets.top
        } action: { _, offset in
            scrolled = offset
            let condensed = rule.scrolled(to: offset)
            if chrome.condensed != condensed {
                withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.condensed = condensed }
            }
        }
        // The circle brought the tabs back: the rule starts again from here.
        .onChange(of: chrome.condensed) { _, condensed in
            if !condensed && rule.condensed { rule.expanded(at: scrolled) }
        }
        .nudgeSoftPage()
    }
}
