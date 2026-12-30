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
                .frame(width: NudgeChrome.menuSide, height: NudgeChrome.menuSide)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: onSoftPage)
        .accessibilityLabel("Menu")
    }
}

/// How far a list tab's bar has frosted over, from how far its list has scrolled (spec 009).
public enum HeaderCollapse {
    /// Scrolling this far frosts it completely.
    public static let distance: CGFloat = 50

    /// 0 at rest, 1 once the list is well under the bar.
    public static func progress(scrolled: CGFloat) -> CGFloat { min(max(scrolled / distance, 0), 1) }
}

/// A tab's or a day's name in its bar, beside the menu: one line, the page's heading. It shrinks only where the streak
/// and stars leave it too little room: a small phone with large text, or a narrow screen.
struct PageName: View {
    let name: String
    /// What VoiceOver reads.
    let spoken: String
    init(_ name: String, spoken: String? = nil) {
        self.name = name
        self.spoken = spoken ?? name
    }

    var body: some View {
        Text(name).font(NudgeFont.pageName).foregroundStyle(NudgeColor.ink).lineLimit(1).minimumScaleFactor(0.35)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isHeader)
    }
}

extension AnyTransition {
    /// One day's name for another's: the old one is gone before the new one comes in, so two names never overlap.
    static var pageName: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.08)),
            removal: .opacity.animation(.easeOut(duration: 0.08)))
    }
}

/// The bar at the top of Friends, Coming up and Notes (spec 009): the menu and the page's name. As the list scrolls, the
/// bar frosts over, reaching a little below the menu and fading out there, so the menu never looks cut off ("Taller bar",
/// 2026-12-14). The bar keeps one height, so the scroll never pushes on it. Put it in the list's `safeAreaBar(edge: .top)`.
public struct PageHeaderBar<Trailing: View>: View {
    let title: String
    let collapse: CGFloat
    let offline: String?
    let onMenu: () -> Void
    let trailing: Trailing

    /// - Parameters:
    ///   - collapse: `HeaderCollapse.progress(scrolled:)`.
    ///   - offline: the words of the line under the name (`OfflineLine`); nil for no line.
    ///   - trailing: Friends' Add a friend (spec 009, open A); nothing on the other tabs.
    public init(
        title: String, collapse: CGFloat, offline: String? = nil, onMenu: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.collapse = collapse
        self.offline = offline
        self.onMenu = onMenu
        self.trailing = trailing()
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                MenuButton(onSoftPage: true, action: onMenu)
                PageName(title)
                Spacer(minLength: NudgeSpace.xs)
                trailing
            }
            .frame(minHeight: 44)
            .padding(.horizontal, NudgeChrome.headerSide)
            OfflineLine(offline, onSoftPage: true)
        }
        // The status bar's blank strip sits above the bar, so the top needs less than the bottom to look even.
        .padding(.top, 2)
        .padding(.bottom, NudgeSpace.m)
        .background { EdgeFrost(strength: collapse) }
    }
}

#Preview("Page header: at rest and scrolled") {
    VStack(spacing: NudgeSpace.xxl) {
        ForEach([0, 1] as [CGFloat], id: \.self) { collapse in
            PageHeaderBar(title: "Friends", collapse: collapse, onMenu: {}) {
                Chip(systemImage: "person.badge.plus", label: "Add a friend") {}
            }
        }
    }
    .frame(maxHeight: .infinity, alignment: .top).nudgeSoftPage()
}

#Preview("Page header, dark") {
    PageHeaderBar(title: "Coming up", collapse: 0, onMenu: {})
        .frame(maxHeight: .infinity, alignment: .top).nudgeSoftPage().preferredColorScheme(.dark)
}
