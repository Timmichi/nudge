import SwiftUI

/// The four tabs in one glass capsule (spec 009, from the motion prototype at 74e433d2): Today, Coming up, Friends,
/// Notes. The picked tab sits on a soft pill that slides to the tab tapped, on the frame's one spring: Tim's "it makes
/// the app, every single page, feel cohesive", so the motion is the prototype's, unchanged.
public struct TabBar: View {
    public enum Tab: String, CaseIterable, Sendable {
        case today = "Today"
        case comingUp = "Coming up"
        case friends = "Friends"
        case notes = "Notes"

        public var systemImage: String {
            switch self {
            case .today: "sparkles"
            case .comingUp: "calendar"
            case .friends: "person.2"
            case .notes: "square.and.pencil"
            }
        }
    }

    @Binding var selection: Tab
    let onSoftPage: Bool
    @Namespace private var pill
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter onSoftPage: over Friends, Coming up or Notes (the glass gets its tint and rim), not Today's sky.
    public init(selection: Binding<Tab>, onSoftPage: Bool = false) {
        _selection = selection
        self.onSoftPage = onSoftPage
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { tab in
                let picked = selection == tab
                Button {
                    withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { selection = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage).font(
                            .system(size: 18, weight: picked ? .semibold : .regular))
                        Text(tab.rawValue).font(NudgeFont.tab).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(TabBar.color(picked: picked, dark: scheme == .dark))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if picked {
                            Capsule().fill(TabBar.pillFill(dark: scheme == .dark))
                                .matchedGeometryEffect(id: "picked", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .padding(5)
        // At least its height; it grows with the largest text sizes rather than clipping its labels.
        .frame(minHeight: NudgeChrome.tabsHeight)
        // Its own height, not all the room it's offered (the tabs fill their capsule).
        .fixedSize(horizontal: false, vertical: true)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: onSoftPage)
    }

    /// The picked tab is berry, the others ink; Obsidian's picked tab is white on its pill instead of berry.
    static func color(picked: Bool, dark: Bool) -> Color {
        switch (picked, dark) {
        case (true, false): NudgeColor.maroon
        case (true, true), (false, false): NudgeColor.ink
        case (false, true): NudgeColor.quiet
        }
    }

    static func pillFill(dark: Bool) -> Color { dark ? .white.opacity(0.09) : NudgeColor.ink.opacity(0.07) }
}

/// The tabs, condensed while a list scrolls down (spec 009): one glass circle with the picked tab's icon. Tapping it
/// brings the tabs back. Give it the same `glassEffectID` as the `TabBar`, so one becomes the other.
public struct TabCircle: View {
    let tab: TabBar.Tab
    let onSoftPage: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    public init(tab: TabBar.Tab, onSoftPage: Bool = true, action: @escaping () -> Void) {
        self.tab = tab
        self.onSoftPage = onSoftPage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: tab.systemImage).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(TabBar.color(picked: true, dark: scheme == .dark))
                .frame(width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: onSoftPage)
        .accessibilityLabel("\(tab.rawValue). Show the tabs")
    }
}

#Preview("Tab bar: tap a tab, the pill slides") {
    @Previewable @State var tab = TabBar.Tab.today
    VStack(spacing: NudgeSpace.l) {
        TabBar(selection: $tab)
        TabCircle(tab: tab) {}
    }
    .padding().frame(maxHeight: .infinity, alignment: .bottom).nudgeSky()
}

#Preview("Tab bar on the soft page, each tab") {
    VStack(spacing: NudgeSpace.s) {
        ForEach(TabBar.Tab.allCases, id: \.self) { tab in TabBar(selection: .constant(tab), onSoftPage: true) }
        TabCircle(tab: .friends) {}
    }
    .padding().nudgeSoftPage()
}

#Preview("Tab bar, dark") {
    VStack(spacing: NudgeSpace.s) {
        TabBar(selection: .constant(.comingUp), onSoftPage: true)
        TabCircle(tab: .comingUp) {}
    }
    .padding().nudgeSoftPage().preferredColorScheme(.dark)
}
