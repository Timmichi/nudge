import SwiftUI

// MARK: Tabs: Today, Coming up, Friends, Notes

enum AppTab: CaseIterable {
    case today, comingUp, friends, notes

    var title: String {
        switch self {
        case .today: "Today"
        case .comingUp: "Coming up"
        case .friends: "Friends"
        case .notes: "Notes"
        }
    }

    var icon: String {
        switch self {
        case .today: "sparkles"
        case .comingUp: "calendar"
        case .friends: "person.2"
        case .notes: "square.and.pencil"
        }
    }
}

/// Each page draws its own background: Today its sky and bubbles, the others plain white. Today stays mounted
/// (hidden, not rebuilt) so its board keeps its state; the pages crossfade on the chrome's spring, as in the app. The chrome (the
/// bottom group, the drawer) lives here, above the pages, so it never restarts on a tab change.
struct RootView: View {
    let resetTuning: () -> Void
    @State private var chrome = ChromeModel()
    @Environment(Tuning.self) private var t
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far a finger has pulled the drawer (from the left edge) or pushed it back.
    @State private var drag: CGFloat = 0
    private let drawerWidth: CGFloat = 300
    private var travel: CGFloat { drawerWidth - 20 }

    /// 0 closed, 1 open; follows the finger while it drags.
    private var progress: CGFloat {
        min(max(((chrome.drawerOpen ? travel : 0) + drag) / travel, 0), 1)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.white.ignoresSafeArea()
            // Reduce Motion: the drawer fades in over the page instead of the page sliding away.
            if progress > 0 && !reduceMotion { Drawer() }
            page
                // A mask that covers the whole screen, so the sky still runs under the status bar.
                .mask { RoundedRectangle(cornerRadius: progress > 0 && !reduceMotion ? 44 : 0).ignoresSafeArea() }
                .shadow(color: .black.opacity(0.18 * progress), radius: 24, x: -6)
                .offset(x: reduceMotion ? 0 : progress * travel)
            if progress > 0 && reduceMotion { Drawer().opacity(progress) }
            // The streak going up takes over the whole screen, the tabs too (F7).
            if let m = chrome.streakMoment {
                StreakMomentView(moment: m, chip: chrome.streakChipFrame, t: t) {
                    chrome.streakLanded(m)
                    chrome.streakMoment = nil
                }
                .id(m.id)
            }
        }
        .sheet(isPresented: Binding(get: { chrome.newPromise }, set: { chrome.newPromise = $0 })) { NewPromiseSheet() }
        // The prototype's panels: here, not on Today, so Today's constant redraws never rebuild them.
        .sheet(isPresented: Binding(get: { chrome.showTuning }, set: { chrome.showTuning = $0 })) { TuningPanel() }
        .sheet(isPresented: Binding(get: { chrome.showStreakLab }, set: { chrome.showStreakLab = $0 })) { StreakLab() }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chrome.pageWidth = $0 }
        .environment(chrome)
        .sensoryFeedback(.selection, trigger: chrome.tab)
        .onAppear { chrome.panelActions.resetTuning = resetTuning }
        .task {
            // For the recordings only: launched with `-demoTabs YES`, the tabs step on their own.
            guard UserDefaults.standard.bool(forKey: "demoTabs") else { return }
            let steps: [AppTab] = [.friends, .comingUp, .today]
            try? await Task.sleep(for: .seconds(1.5))
            for step in steps + steps {
                withAnimation(chromeAnimation(reduceMotion)) { chrome.select(step) }
                try? await Task.sleep(for: .seconds(1.6))
            }
        }
    }

    private var page: some View {
        ZStack {
            UpNextView()
                .opacity(chrome.tab == .today ? 1 : 0)
                .allowsHitTesting(chrome.tab == .today)
            // As in the app (spec 009): every page stays mounted and crossfades on the chrome's spring.
            ForEach([AppTab.comingUp, .friends, .notes], id: \.self) { page in
                ListPage(tab: page)
                    .opacity(chrome.tab == page ? 1 : 0)
                    .allowsHitTesting(chrome.tab == page)
            }
        }
        .ignoresSafeArea(.keyboard)
        .overlay {
            if chrome.input != nil {
                // A light frosted veil over the page while typing: still there, just quieter.
                Rectangle().fill(.ultraThinMaterial).opacity(0.55).ignoresSafeArea()
                    .onTapGesture { withAnimation(chromeAnimation(reduceMotion)) { chrome.input = nil; chrome.draft = "" } }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { BottomChrome() }
        // For the recordings only: which option this is, in large type.
        .overlay {
            if UserDefaults.standard.bool(forKey: "demoTabs") {
                Text(chrome.titleRolls ? "A\nline + title roll" : "B\nline rolls only")
                    .font(.system(size: 34, weight: .heavy)).multilineTextAlignment(.center)
                    .foregroundStyle(.white).padding(.horizontal, 22).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.75)))
                    .offset(y: 120)
                    .allowsHitTesting(false)
            }
        }
        // Swipe in from the left edge to pull the drawer open.
        .overlay(alignment: .leading) {
            if !chrome.drawerOpen && chrome.input == nil {
                Color.clear
                    .frame(width: 20)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                        .onChanged { drag = max($0.translation.width, 0) }
                        .onEnded { v in
                            finish(open: v.translation.width > travel * 0.35 || v.predictedEndTranslation.width > travel * 0.7)
                        })
            }
        }
        .overlay {
            if progress > 0 {
                Color.black.opacity(0.22 * progress).ignoresSafeArea()
                    .onTapGesture { finish(open: false) }
                    .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                        .onChanged { drag = min($0.translation.width, 0) }
                        .onEnded { v in
                            finish(open: v.translation.width > -travel * 0.3 && v.predictedEndTranslation.width > -travel * 0.6)
                        })
            }
        }
        .animation(chromeAnimation(reduceMotion), value: chrome.input)
    }

    private func finish(open: Bool) {
        withAnimation(chromeAnimation(reduceMotion)) {
            chrome.drawerOpen = open
            drag = 0
        }
    }
}

// MARK: The plain pages (stubs, enough rows to scroll)

struct ListPage: View {
    let tab: AppTab
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the list has scrolled: the header collapses over the first 50 pt.
    @State private var scrolled: CGFloat = 0
    /// Where the scroll last turned: moving 30 pt past it, one way or the other, condenses or expands the bottom.
    @State private var anchor: CGFloat = 0

    /// 0 at rest, 1 once the big title has scrolled up into the bar.
    private var collapse: CGFloat { min(max(scrolled / 50, 0), 1) }

    /// Rows scroll under the header's frosted bar rather than being cut off, fading out at its bottom edge. At the bottom they run whole under the floating glass, with no fade: only the
    /// glass blurs what's behind it.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                bigTitle
                switch tab {
                case .friends: friends
                case .comingUp: comingUp
                default: notes
                }
            }
            .padding(.horizontal, 22)
            // The big title where Today's sits, so on a tab change it rolls (A) or fades (B) in one place.
            .padding(.top, -10)
        }
        .contentMargins(.bottom, 150, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaBar(edge: .top) { header }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            scrolled = y
            if chrome.tab == tab { condense(at: y) }
        }
        .background(PageBackground().ignoresSafeArea())
    }

    /// Scrolling down a list shrinks the tabs to one circle; scrolling back up (or reaching the top)
    /// brings them back.
    private func condense(at y: CGFloat) {
        let set = { (on: Bool) in
            guard chrome.condensed != on else { return }
            withAnimation(chromeAnimation(reduceMotion)) { chrome.condensed = on }
        }
        if y < 24 {
            set(false)
            anchor = y
        } else if chrome.condensed ? y > anchor : y < anchor {
            anchor = y
        } else if abs(y - anchor) > 30 {
            set(y > anchor)
            anchor = y
        }
    }

    /// The header collapses as the list scrolls (like iOS large titles): the big title, the list's first line, scrolls up
    /// under the frosted bar, shrinking toward the menu, while the bar's small line gives way to the title in one line.
    /// The bar keeps one height, so the scroll never pushes on it; the menu and the title share one centre line, with
    /// even room above and below inside the frosted bar. With Reduce Motion the title only crossfades.
    private var header: some View {
        HStack(spacing: 10) {
            MenuButton()
            ZStack(alignment: .leading) {
                // Every header says the tab showing's small line, the hidden pages' and Today's too, so on a tab
                // change the page fading out and the page fading in show one line rolling (A and B).
                Text(chrome.shownLine).eyebrowStyle()
                    .opacity(1 - min(collapse * 2, 1))
                Text(title)
                    .contentTransition(chrome.titleRolls && !reduceMotion ? .numericText() : .opacity)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .opacity(fadeIn)
                    .offset(y: reduceMotion ? 0 : (1 - fadeIn) * 6)
            }
            Spacer(minLength: 4)
        }
        // Today's top row exactly (height 46, 4 pt up), so on a tab change the small line rolls in one place.
        .frame(height: 46)
        .padding(.horizontal, 22)
        .padding(.top, -4)
        .padding(.bottom, 12)
        .background { frost }
    }

    /// The bar's frost: it comes in as the list scrolls under it and fades out at its bottom edge rather than
    /// stopping on a line. (The system's soft edge alone is too faint to carry the glass circle.)
    private var frost: some View {
        Rectangle()
            .fill(.regularMaterial)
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

    /// The bar's one-line title arrives over the last part of the collapse.
    private var fadeIn: CGFloat { min(max((collapse - 0.55) / 0.45, 0), 1) }

    /// A: the tab showing's title, rolling to the next one's on a tab change. B: this page's own, fading with it.
    private var title: String { chrome.titleRolls ? chrome.shownTitle : tab.title }

    private var bigTitle: some View {
        Text(title)
            .contentTransition(chrome.titleRolls && !reduceMotion ? .numericText() : .opacity)
            .font(.system(size: 32, weight: .bold, design: .rounded))
            .foregroundStyle(Palette.ink)
            .scaleEffect(reduceMotion ? 1 : 1 - 0.45 * collapse, anchor: .leading)
            .offset(x: reduceMotion ? 0 : 54 * collapse)
            .opacity(1 - fadeIn)
            .frame(height: 42)
            .padding(.bottom, 10)
    }

    /// A list's small line, in the app's words.
    static func line(for tab: AppTab) -> String {
        switch tab {
        case .friends: "\(people.count) FRIENDS · 2 NEED YOU"
        case .comingUp: "\(days.flatMap(\.items).filter(\.promise).count) PROMISES AHEAD"
        default: "\(noteLines.count) NOTES"
        }
    }

    private func matches(_ text: String) -> Bool {
        let q = chrome.searchText.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || text.localizedCaseInsensitiveContains(q)
    }

    // Friends: who needs you first, then everyone else.
    private static let people: [(face: String?, name: String, line: String, pips: Int)] = [
        ("noah", "Noah", "Rhythm due Sat", 2), ("mom", "Mom", "Birthday in 6 days", 2),
        ("sam", "Sam", "Rhythm due Dec 2", 4), ("priya", "Priya", "Rhythm due Dec 3", 3),
        ("leo", "Leo", "Rhythm due Dec 4", 3), (nil, "Maya", "Rhythm due Dec 6", 3),
        (nil, "Rachel", "Rhythm due Dec 7", 4), (nil, "Jonah", "Rhythm due Dec 9", 5),
        (nil, "Ava", "Rhythm due Dec 11", 3), (nil, "Theo", "Rhythm due Dec 12", 4),
        (nil, "Grace", "Rhythm due Dec 14", 5), (nil, "Dad", "Rhythm due Dec 15", 4),
        (nil, "Lena", "Rhythm due Dec 18", 3), (nil, "Marcus", "Rhythm due Dec 20", 5),
    ]

    @ViewBuilder private var friends: some View {
        let shown = Array(Self.people.enumerated()).filter { matches($0.element.name) }
        if chrome.searchText.isEmpty {
            section("THIS WEEK · 2")
            friendCard(Array(shown.prefix(2)))
            section("EVERYONE ELSE")
            friendCard(Array(shown.dropFirst(2)))
        } else {
            friendCard(shown).padding(.top, 12)
        }
    }

    private func friendCard(_ rows: [(offset: Int, element: (face: String?, name: String, line: String, pips: Int))]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.offset) { k, row in
                let p = row.element
                HStack(spacing: 14) {
                    face(p.face, p.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text(p.line).font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(0..<5, id: \.self) { i in
                            Capsule().fill(i < p.pips ? Palette.gold : Palette.ink.opacity(0.12)).frame(width: 12, height: 4)
                        }
                    }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                }
                .padding(.vertical, 10)
                if k < rows.count - 1 {
                    Rectangle().fill(Palette.ink.opacity(0.07)).frame(height: 1).padding(.leading, 58)
                }
            }
        }
        .padding(.horizontal, 14)
        .pageCard(radius: 20)
    }

    // Coming up: promises and reminders by day, on white cards with a hairline edge.
    private static let days: [(day: String, items: [(title: String, line: String, promise: Bool)])] = [
        ("Sat, Nov 28", [("Help Mathias move his couch", "Promise · 2 PM", true), ("Chest day at the gym", "Reminder", false)]),
        ("Sun, Nov 29", [("Give Leo his book back", "Promise", true), ("Pray for Noah's interview", "Promise", true)]),
        ("Mon, Nov 30", [("Call Rachel", "Daily promise", true), ("Buy ingredients", "Reminder", false)]),
        ("Tue, Dec 1", [("Bring some soup to Noah", "Promise", true)]),
        ("Thu, Dec 3", [("Basketball with Sam", "Promise · 6 PM", true), ("Pick up Sam's jersey", "Reminder", false)]),
        ("Sat, Dec 5", [("Mom's birthday dinner", "Promise · 7 PM", true)]),
        ("Tue, Dec 8", [("Ask Priya how the offer went", "Promise", true)]),
    ]

    private var comingUp: some View {
        ForEach(Array(Self.days.enumerated()).filter { d in d.element.items.contains { matches($0.title) } }, id: \.offset) { _, d in
            Text(d.day).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                .padding(.top, 18).padding(.bottom, 8)
            VStack(spacing: 8) {
                ForEach(Array(d.items.enumerated()).filter { matches($0.element.title) }, id: \.offset) { _, item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text(item.line).font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                        }
                        Spacer()
                        if item.promise {
                            Image("stamp-handshake").resizable().renderingMode(.template).scaledToFit()
                                .foregroundStyle(Palette.maroon).frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "bell").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .pageCard()
                }
            }
        }
    }

    // Notes: a stub.
    private static let noteLines = [
        "Noah starts the new job on Monday", "Mom wants the blue scarf, not the grey one", "Sam's jersey number is 23",
        "Priya's offer: hear back by Friday", "Leo's book: The Overstory", "Rachel's kids: Ella and Finn",
    ]

    private var notes: some View {
        ForEach(Self.noteLines.filter(matches), id: \.self) { line in
            Text(line).font(.system(size: 16)).foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .pageCard()
                .padding(.top, 10)
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .bold)).kerning(1.2).foregroundStyle(Palette.inkSoft)
            .padding(.top, 16).padding(.bottom, 4)
    }

    private func face(_ asset: String?, _ name: String) -> some View {
        Group {
            if let asset {
                Image("head-\(asset)").resizable().scaledToFill()
            } else {
                Text(name.prefix(1)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.softBlue)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .overlay(Circle().stroke(Palette.ink.opacity(0.08), lineWidth: 1))
    }
}
