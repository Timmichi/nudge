import SwiftUI

/// The menu (spec 009): ≡ in a 44 pt glass circle at the top left of every tab. It opens the drawer.
public struct MenuButton: View {
    let onSoftPage: Bool
    let action: () -> Void

    public init(onSoftPage: Bool, action: @escaping () -> Void) {
        self.onSoftPage = onSoftPage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "line.3.horizontal").font(.system(size: 19, weight: .semibold))
                .foregroundStyle(NudgeColor.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: onSoftPage)
        .accessibilityLabel("Menu")
    }
}

/// How far a list tab's header has collapsed, from how far its list has scrolled (spec 009, like iOS large titles).
public enum HeaderCollapse {
    /// Scrolling this far collapses the header completely.
    public static let distance: CGFloat = 50

    /// 0 at rest, 1 once the big title has scrolled up into the bar.
    public static func progress(scrolled: CGFloat) -> CGFloat { min(max(scrolled / distance, 0), 1) }

    /// The bar's one-line title fades in over the last 45% of the collapse.
    public static func barTitle(_ progress: CGFloat) -> CGFloat { min(max((progress - 0.55) / 0.45, 0), 1) }

    /// The small line fades out over the first half.
    public static func smallLine(_ progress: CGFloat) -> CGFloat { 1 - min(progress * 2, 1) }
}

/// The bar at the top of Friends, Coming up and Notes (spec 009): the menu and the small line ("14 FRIENDS"). As the
/// list scrolls, the small line gives way to the page's title in one line and the bar frosts over, reaching a little
/// below the menu and fading out there, so the menu never looks cut off ("Taller bar", 2026-12-14). The bar keeps one
/// height, so the scroll never pushes on it. Put it in the list's `safeAreaBar(edge: .top)`, with `PageTitle` as the
/// list's first line.
public struct PageHeaderBar<Trailing: View>: View {
    let line: String
    let title: String
    let collapse: CGFloat
    let onMenu: () -> Void
    let trailing: Trailing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - collapse: `HeaderCollapse.progress(scrolled:)`.
    ///   - trailing: Friends' Add a friend (spec 009, open A); nothing on the other tabs.
    public init(
        line: String, title: String, collapse: CGFloat, onMenu: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.line = line
        self.title = title
        self.collapse = collapse
        self.onMenu = onMenu
        self.trailing = trailing()
    }

    public var body: some View {
        let titleIn = HeaderCollapse.barTitle(collapse)
        HStack(spacing: 10) {
            MenuButton(onSoftPage: true, action: onMenu)
            ZStack(alignment: .leading) {
                Text(line).eyebrow(.header).foregroundStyle(NudgeColor.headerLine).lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .opacity(HeaderCollapse.smallLine(collapse))
                // The title crossfades on a tab change, even when the bar's words roll (spec 009, Tim 2026-12-15).
                Text(title).font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink).lineLimit(1)
                    .contentTransition(.opacity)
                    .opacity(titleIn)
                    .offset(y: reduceMotion ? 0 : (1 - titleIn) * 6)
                    .accessibilityHidden(titleIn < 0.5)
            }
            Spacer(minLength: NudgeSpace.xs)
            trailing
        }
        .frame(minHeight: 44)
        .padding(.horizontal, NudgeChrome.headerSide)
        // The status bar's blank strip sits above the bar, so the top needs less than the bottom to look even.
        .padding(.top, 2)
        .padding(.bottom, NudgeSpace.m)
        .background { frost }
    }

    /// The frost comes in as the list scrolls under the bar and fades out below it rather than stopping on a line.
    private var frost: some View {
        Rectangle().fill(.regularMaterial)
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22)
                }
            }
            .padding(.bottom, -14)
            .opacity(collapse)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }
}

/// A list tab's big title, the list's first line (spec 009): as the list scrolls it shrinks toward the menu and fades
/// as the bar's one-line title arrives. With Reduce Motion it only fades.
public struct PageTitle: View {
    let title: String
    let collapse: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ title: String, collapse: CGFloat) {
        self.title = title
        self.collapse = collapse
    }

    public var body: some View {
        Text(title).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
            .scaleEffect(reduceMotion ? 1 : 1 - 0.45 * collapse, anchor: .leading)
            .offset(x: reduceMotion ? 0 : 54 * collapse)
            .opacity(1 - HeaderCollapse.barTitle(collapse))
            .frame(height: 42, alignment: .leading)
            .padding(.bottom, 10)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Page header: at rest, halfway, collapsed") {
    VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
        ForEach([0, 0.5, 1] as [CGFloat], id: \.self) { collapse in
            VStack(alignment: .leading, spacing: 0) {
                PageHeaderBar(line: "14 friends", title: "Friends", collapse: collapse, onMenu: {}) {
                    Chip(systemImage: "person.badge.plus", label: "Add a friend") {}
                }
                PageTitle("Friends", collapse: collapse).padding(.horizontal, NudgeChrome.headerSide)
            }
        }
    }
    .frame(maxHeight: .infinity, alignment: .top).nudgeSoftPage()
}

#Preview("Page header, dark") {
    VStack(alignment: .leading, spacing: 0) {
        PageHeaderBar(line: "3 promises ahead", title: "Coming up", collapse: 0, onMenu: {})
        PageTitle("Coming up", collapse: 0).padding(.horizontal, NudgeChrome.headerSide)
    }
    .frame(maxHeight: .infinity, alignment: .top).nudgeSoftPage().preferredColorScheme(.dark)
}
