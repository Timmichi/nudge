import Combine
import NudgeUI
import SwiftUI

/// The Friends tab (spec F2; frames Friends/list-ghosts and Friends/search): who needs you first, then this week,
/// then everyone else, with friends on a break folded at the bottom. Search ends with "Add … as a friend".
struct FriendsView: View {
    enum Order {
        case whoNeedsYou, aToZ
    }

    let store: FriendsStore
    let photos: ContactPhotos
    /// Everything that repeats, as Coming up last read it, for a friend's page to open on.
    let repeating: [RepeatItem]
    let flame: FlameNow
    /// Opens the add-a-friend sheet, with what was typed in search as the name.
    var onAdd: (String) -> Void = { _ in }
    /// "Make a promise" in a friend's menu (spec F4, "What you can do", 1).
    var onPromise: (FriendItem) -> Void = { _ in }
    var onReminder: (FriendItem) -> Void = { _ in }
    /// What's ahead with a friend, and opening one of them from their page.
    var ahead: (String) -> [ComingUpDay] = { _ in [] }
    var onOpenPromise: (PromiseItem) -> Void = { _ in }
    var onOpenReminder: (ReminderItem) -> Void = { _ in }
    /// Where those are saved, for their pills on the page.
    let today: TodayStore
    @State private var order = Order.whoNeedsYou
    @State private var breakShown = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ChromeState.self) private var chrome
    /// Friends is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    @State private var sheet: FriendSheet?
    /// The friend whose page is open.
    @State private var opened: String?

    /// What's typed in search at the bottom (spec 009). Only the tab showing filters by it, so a hidden list keeps its
    /// rows and its scroll.
    private var search: String { shown ? chrome.searchText : "" }

    var body: some View {
        ListPage(tab: .friends, pinned: { donePill }) {
            if chrome.showsFilters(on: .friends) {
                ListFilters(tab: .friends) {
                    FilterChip("Who needs you", selected: order == .whoNeedsYou) { order = .whoNeedsYou }
                    FilterChip("A to Z", selected: order == .aToZ) { order = .aToZ }
                }
            }
            if let problem = store.problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
            content
        }
        // HomeView reads the list with Today, so opening the tab shows it at once; it tries again only if that failed.
        .refreshable { await store.load() }
        .onChange(of: shown) { _, shown in
            if shown && store.state == .failed { Task { await store.load() } }
        }
        // Photos are read from Contacts whenever the list changes, so a new photo there shows up here.
        .task(id: contactIds) { await photos.load(contactIds) }
        // Groups and status lines are worked out for a day ("Rhythm due today"), so read them again when the day
        // changes and when Nudge comes back to the front (from CodeRabbit).
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in Task { await store.load() }
        }
        .onChange(of: scenePhase) { old, new in
            if old != .active && new == .active {
                Task {
                    await store.load()
                    await photos.load(contactIds)
                }
            }
        }
        .nudgeSheet(isPresented: sheetShown) {
            if let sheet { sheetView(sheet) }
        }
        .navigationDestination(item: $opened) { id in
            FriendPage(
                id: id, store: store, photos: photos, repeating: repeating, flame: flame, ahead: ahead(id),
                today: today,
                opens: .init(
                    promise: onOpenPromise, reminder: onOpenReminder, newPromise: onPromise, newReminder: onReminder))
        }
    }

    private var sheetShown: Binding<Bool> {
        Binding {
            sheet != nil
        } set: {
            if !$0 { sheet = nil }
        }
    }

    /// The done pill for the last "We caught up" (F7's pill, under the filters).
    private var donePill: some View {
        ZStack(alignment: .top) {
            if let pill = store.pill {
                // A tap on its Undo reaches it with empty search open.
                pill.toastFrame(
                    in: chrome, shown: shown, above: chrome.pillTop(on: .friends), overTray: false
                )
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    chrome.donePillHeight = $0
                }
                .padding(.horizontal, NudgeSpace.l).padding(.top, chrome.pillTop(on: .friends))
                .animation(NudgeMotion.settle, value: chrome.pillTop(on: .friends))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(NudgeMotion.settle, value: store.done)
    }

    @ViewBuilder private func sheetView(_ shown: FriendSheet) -> some View {
        let close = { sheet = nil }
        switch shown {
        case .caughtUp(let friend):
            CaughtUpSheet(
                friend: friend, store: store, board: today, photos: photos,
                saved: { store.show($0, with: plainName(friend.name)) }, close: close)
        case .rhythm(let friend): RhythmSheet(friend: friend, store: store, flame: flame, close: close)
        case .hopes(let friend): HopesSheet(friend: friend, store: store, close: close)
        case .edit(let friend): EditFriendSheet(friend: friend, store: store, photos: photos, close: close)
        // A new break waits inside a closed fold, like every break (from CodeRabbit).
        case .takeBreak(let friend):
            BreakSheet(friend: friend, store: store, flame: flame, taken: { breakShown = false }, close: close)
        case .remove(let friend): RemoveFriendSheet(friend: friend, store: store, flame: flame, close: close)
        }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't load your friends.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let groups):
            if !search.isEmpty {
                searchResults
            } else if groups.allSatisfy(\.friends.isEmpty) {
                empty
            } else {
                list(groups)
            }
        }
    }

    @ViewBuilder private func list(_ groups: [FriendGroup]) -> some View {
        let shown = groups.filter { $0.kind != .takingABreak && !$0.friends.isEmpty }
        VStack(spacing: 0) {
            switch order {
            case .whoNeedsYou:
                // Nobody needs you this week: one line, then everyone (spec F2).
                if !shown.contains(where: { $0.kind == .needsYou || $0.kind == .thisWeek }) {
                    Text("You're caught up with everyone.").font(NudgeFont.textStrong)
                        .foregroundStyle(NudgeColor.sage).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, NudgeSpace.l)
                }
                ForEach(shown) { group in
                    ListHeader(group.title, count: group.kind == .everyoneElse ? nil : group.friends.count)
                    card(group.friends)
                }
            case .aToZ:
                let everyone = shown.flatMap(\.friends).sorted(by: Self.byName)
                ListHeader("A to Z", count: everyone.count)
                card(everyone)
            }
            if let resting = groups.first(where: { $0.kind == .takingABreak }), !resting.friends.isEmpty {
                breakFold(resting.friends)
            }
        }
    }

    /// Friends on a break, folded until tapped.
    @ViewBuilder private func breakFold(_ friends: [FriendItem]) -> some View {
        Button {
            withAnimation(NudgeMotion.settle) { breakShown.toggle() }
        } label: {
            HStack {
                ListHeader("Taking a break", count: friends.count)
                Image(systemName: breakShown ? "chevron.up" : "chevron.down").font(NudgeFont.caption)
                    .foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.s)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(breakShown ? "Shown" : "Folded")
        // In the server's order, unless the list is A to Z (from CodeRabbit).
        if breakShown { card(order == .aToZ ? friends.sorted(by: Self.byName) : friends) }
    }

    /// A group's rows on a white card (spec 009).
    private func card(_ friends: [FriendItem]) -> some View {
        VStack(spacing: 0) { rows(friends) }
            .padding(.horizontal, NudgeSpace.l)
            .nudgeCard(radius: NudgeRadius.row)
    }

    /// Tapping a row opens the friend's page; holding it opens its menu (spec F2, flow 3).
    private func rows(_ friends: [FriendItem]) -> some View {
        let promises = today.board?.openPromises ?? [:]
        return ForEach(friends) { friend in
            FriendRow(
                name: friend.name, fullName: friend.initialsName, photo: photos.photo(for: friend.contactId),
                status: friend.rowLine(promises[friend.id]), tag: friend.standing?.tag
            ) {
                opened = friend.id
            }
            .tabTip(
                .friends, "Tap \(plainName(friend.name)) to see more",
                line: "Your plans, notes and how often you catch up."
            ) { opened = friend.id }
            .contextMenu {
                Button("Make a promise", systemImage: "calendar.badge.plus") { onPromise(friend) }
                Button("Make a reminder", systemImage: "bell") { onReminder(friend) }
                Button("We caught up", systemImage: "checkmark") { sheet = .caughtUp(friend) }
                Button("Change rhythm", systemImage: "arrow.triangle.2.circlepath") { sheet = .rhythm(friend) }
                Button("Edit", systemImage: "pencil") { sheet = .edit(friend) }
                if friend.onBreak == nil {
                    Button("Take a break", systemImage: "moon.zzz") { sheet = .takeBreak(friend) }
                } else {
                    Button("End break", systemImage: "sun.max") {
                        Task {
                            store.problem =
                                await store.endBreak(friend.id)
                                ? nil : "Couldn't end the break with \(plainName(friend.name)). Try again."
                        }
                    }
                }
                Button("Remove \(plainName(friend.name))", systemImage: "trash", role: .destructive) {
                    sheet = .remove(friend)
                }
            }
        }
    }

    /// Friends whose name has what was typed, then "Add … as a friend".
    @ViewBuilder private var searchResults: some View {
        let typed = search.trimmingCharacters(in: .whitespaces)
        // The whole name ("Kim" finds Sam Kim) or the name the list shows ("Sam K.").
        let matches = store.all.filter {
            $0.fullName.localizedStandardContains(typed) || $0.name.localizedStandardContains(typed)
        }
        .sorted(by: Self.byName)
        VStack(spacing: 0) {
            if !matches.isEmpty {
                ListHeader("Friends", count: matches.count)
                card(matches)
            }
        }
        if !typed.isEmpty {
            NudgeButton("Add “\(typed)” as a friend", systemImage: "person.badge.plus", kind: .outlined) {
                onAdd(typed)
            }
            .padding(.top, NudgeSpace.s)
        }
    }

    /// No friends yet: the same question as the empty Today.
    private var empty: some View {
        VStack(spacing: NudgeSpace.m) {
            Group {
                Text("Who do you want to keep up with?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                Text("Add the people who matter most first. Just a name is enough.")
                    .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
            // Not around the button too: at the largest text size that made every tab wider than an iPhone SE.
            .multilineTextAlignment(.center).padding(.horizontal, NudgeSpace.l)
            NudgeButton("Add a friend", systemImage: "person.badge.plus", kind: .soft) { onAdd("") }.fixedSize()
        }
        .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl * 2)
    }

    private var contactIds: [String] { store.all.compactMap(\.contactId) }

    private static func byName(_ a: FriendItem, _ b: FriendItem) -> Bool {
        a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}
