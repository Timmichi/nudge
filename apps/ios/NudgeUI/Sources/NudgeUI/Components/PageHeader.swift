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
    /// A pill has its place: its words are clear, so it keeps its room and stays VoiceOver's heading.
    let away: Bool
    init(_ name: String, spoken: String? = nil, away: Bool = false) {
        self.name = name
        self.spoken = spoken ?? name
        self.away = away
    }

    var body: some View {
        Text(name).font(NudgeFont.pageName).foregroundStyle(NudgeColor.ink.opacity(away ? 0 : 1))
            .lineLimit(1).minimumScaleFactor(0.35)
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

extension VerticalAlignment {
    private enum TitleRow: AlignmentID {
        static func defaultValue(in pill: ViewDimensions) -> CGFloat { pill[.top] }
    }

    /// Puts a pill in the bar's row: centred on the menu, or from the row's top down when it's taller than the row.
    static let titleRow = VerticalAlignment(TitleRow.self)
}

extension EnvironmentValues {
    /// The side a pill's words start from: the middle of the page, or the left in the place of a page's name.
    @Entry var pillSide = HorizontalAlignment.center
}

/// The bar at the top of Friends, Coming up and Notes (spec 009): the menu and the page's name. As the list scrolls, the
/// bar frosts over, reaching a little below the menu and fading out there, so the menu never looks cut off ("Taller bar",
/// 2026-12-14). The bar keeps one height, so the scroll never pushes on it. Put it in the list's `safeAreaBar(edge: .top)`,
/// and a `PageNamePlace` over the two for the pills that take the name's place.
public struct PageHeaderBar<Trailing: View>: View {
    let title: String
    let collapse: CGFloat
    let nameAway: Bool
    let onMenu: () -> Void
    let trailing: Trailing

    /// - Parameters:
    ///   - collapse: `HeaderCollapse.progress(scrolled:)`.
    ///   - nameAway: a pill shows in the name's place.
    ///   - trailing: Friends' Add a friend (spec 009, open A); nothing on the other tabs.
    public init(
        title: String, collapse: CGFloat, nameAway: Bool = false, onMenu: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.collapse = collapse
        self.nameAway = nameAway
        self.onMenu = onMenu
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: PageHeaderRow.gap) {
            MenuButton(onSoftPage: true, action: onMenu)
            PageName(title, away: nameAway)
                .animation(nameAway ? .wordsOut : .wordsIn, value: nameAway)
                // Another tab's name is there at once.
                .id(title).transition(.identity)
            Spacer(minLength: NudgeSpace.xs)
            trailing
        }
        .frame(minHeight: 44)
        .padding(.horizontal, NudgeChrome.headerSide)
        // The status bar's blank strip sits above the bar, so the top needs less than the bottom to look even.
        .padding(.top, PageHeaderRow.top)
        .padding(.bottom, NudgeSpace.m)
        .background { EdgeFrost(strength: collapse) }
    }
}

private enum PageHeaderRow {
    /// Between the menu, the name and the button at the end.
    static let gap: CGFloat = 10
    static let top: CGFloat = 2
}

/// Where a pill takes the page's name's place (Tim, 2026-12-26): beside the menu, centred on it, stopping before the
/// button at the end. A tall one grows down over the page. Over the bar and the page, because a bar takes no taps below
/// itself and blurs what's under all it holds.
public struct PageNamePlace<Pill: View>: View {
    let besideButton: Bool
    let pill: Pill

    /// - Parameters:
    ///   - besideButton: the bar has a button at the end (Friends' Add a friend).
    ///   - pill: a `ToastStack`, coming and going with `.wordsSwap`.
    public init(besideButton: Bool, @ViewBuilder pill: () -> Pill) {
        self.besideButton = besideButton
        self.pill = pill()
    }

    public var body: some View {
        let button = NudgeChrome.menuSide + PageHeaderRow.gap
        ZStack {
            // At the largest text sizes the name is taller than the menu, and the bar's row with it.
            PageName(" ").hidden()
            Color.clear.frame(height: NudgeChrome.menuSide)
                .overlay(alignment: Alignment(horizontal: .leading, vertical: .titleRow)) {
                    // As tall as its words, however tall the row.
                    pill.fixedSize(horizontal: false, vertical: true).environment(\.pillSide, .leading)
                }
        }
        .padding(.leading, NudgeChrome.headerSide + button)
        .padding(.trailing, NudgeChrome.headerSide + (besideButton ? button : 0))
        .padding(.top, PageHeaderRow.top)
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
