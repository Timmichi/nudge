import SwiftUI

// MARK: Tabs: Today, Coming up, Friends, Notes over one shared, slowly drifting backdrop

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
/// (hidden, not rebuilt) so its board keeps its state; the pages swap in one frame, as in the app. The chrome (the
/// bottom row, the bell's sheet, the drawer) lives here, above the pages, so it never restarts on a tab change.
struct RootView: View {
    let resetTuning: () -> Void
    @State private var chrome = ChromeModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let drawerWidth: CGFloat = 300

    var body: some View {
        ZStack(alignment: .leading) {
            Color.white.ignoresSafeArea()
            // Reduce Motion: the drawer fades in over the page instead of the page sliding away.
            if chrome.drawerOpen && !reduceMotion { Drawer() }
            page
                // A mask that covers the whole screen, so the sky still runs under the status bar.
                .mask { RoundedRectangle(cornerRadius: chrome.drawerOpen && !reduceMotion ? 44 : 0).ignoresSafeArea() }
                .shadow(color: .black.opacity(chrome.drawerOpen ? 0.18 : 0), radius: 24, x: -6)
                .offset(x: chrome.drawerOpen && !reduceMotion ? drawerWidth - 20 : 0)
            if chrome.drawerOpen && reduceMotion { Drawer().transition(.opacity) }
        }
        .environment(chrome)
        .sensoryFeedback(.selection, trigger: chrome.tab)
        .animation(chromeAnimation(reduceMotion), value: chrome.drawerOpen)
    }

    private var page: some View {
        ZStack {
            UpNextView(resetTuning: resetTuning)
                .opacity(chrome.tab == .today ? 1 : 0)
                .allowsHitTesting(chrome.tab == .today)
            if chrome.tab != .today {
                ListPage(tab: chrome.tab)
            }
        }
        .ignoresSafeArea(.keyboard)
        .overlay {
            if chrome.input != nil {
                Color.black.opacity(0.08).ignoresSafeArea()
                    .onTapGesture { withAnimation(chromeAnimation(reduceMotion)) { chrome.input = nil; chrome.draft = "" } }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { BottomChrome() }
        .overlay(alignment: .top) {
            if chrome.bellOpen {
                ZStack(alignment: .top) {
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                        .onTapGesture { withAnimation(chromeAnimation(reduceMotion)) { chrome.bellOpen = false } }
                    BellSheet()
                        .padding(.horizontal, 16)
                        .padding(.top, 44)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.85, anchor: .topTrailing).combined(with: .opacity))
                }
            }
        }
        .overlay {
            if chrome.drawerOpen {
                Color.black.opacity(0.22).ignoresSafeArea()
                    .onTapGesture { close() }
                    .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.width < -40 { close() } })
                    .transition(.opacity)
            }
        }
        .animation(chromeAnimation(reduceMotion), value: chrome.bellOpen)
        .animation(chromeAnimation(reduceMotion), value: chrome.input)
    }

    private func close() {
        withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = false }
    }
}

// MARK: The plain pages (stubs, enough rows to scroll)

struct ListPage: View {
    let tab: AppTab
    @Environment(ChromeModel.self) private var chrome
    @State private var settle: Task<Void, Never>?

    /// Rows scroll under the header on the system's frosted (hard) scroll edge rather than being cut off. At the
    /// bottom they run whole under the floating glass, with no fade: only the glass blurs what's behind it.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch tab {
                case .friends: friends
                case .comingUp: comingUp
                default: notes
                }
            }
            .padding(.horizontal, 22)
        }
        .contentMargins(.bottom, 150, for: .scrollContent)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaBar(edge: .top) { header }
        .onScrollPhaseChange { _, phase in
            settle?.cancel()
            if phase.isScrolling {
                chrome.compact = true
            } else {
                settle = Task {
                    try? await Task.sleep(for: .seconds(0.5))
                    if !Task.isCancelled { chrome.compact = false }
                }
            }
        }
        .onDisappear { chrome.compact = false }
        .background(Color.white.ignoresSafeArea())
    }

    /// The same two rows as Today's header, so the photo, eyebrow, bell and title line up on every page.
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HeaderTopRow(eyebrow: eyebrow, search: tab != .notes)
            Text(tab.title)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .frame(height: 42)
        }
        .padding(.horizontal, 22)
        .padding(.top, -8)
        .padding(.bottom, 10)
    }

    private var eyebrow: String {
        switch tab {
        case .friends: "\(Self.people.count) FRIENDS"
        case .comingUp: "\(Self.days.flatMap(\.items).filter(\.promise).count) PROMISES AHEAD"
        default: "\(Self.noteLines.count) NOTES"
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

    private var friends: some View {
        ForEach(Array(Self.people.enumerated()).filter { matches($0.element.name) }, id: \.offset) { i, p in
            if chrome.searchText.isEmpty && i == 0 { section("THIS WEEK · 2") }
            if chrome.searchText.isEmpty && i == 2 { section("EVERYONE ELSE") }
            HStack(spacing: 14) {
                face(p.face, p.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(p.line).font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                }
                Spacer()
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { k in
                        Capsule().fill(k < p.pips ? Palette.gold : Palette.ink.opacity(0.12)).frame(width: 12, height: 4)
                    }
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.vertical, 10)
        }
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
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.ink.opacity(0.08), lineWidth: 1))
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
        ForEach(Self.noteLines, id: \.self) { line in
            Text(line).font(.system(size: 16)).foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.ink.opacity(0.08), lineWidth: 1))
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
