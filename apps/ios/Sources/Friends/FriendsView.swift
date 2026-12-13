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
    @Binding var tab: TabBar.Tab
    var onSettings: () -> Void = {}
    /// Opens the add-a-friend sheet, with what was typed in search as the name.
    var onAdd: (String) -> Void = { _ in }
    /// "Make a promise" in a friend's menu (spec F4, "What you can do", 1).
    var onPromise: (FriendItem) -> Void = { _ in }
    @State private var search = ""
    @State private var order = Order.whoNeedsYou
    @State private var breakShown = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var sheet: FriendSheet?
    /// A change from the menu that didn't go through, said under the chips (from CodeRabbit).
    @State private var problem: String?
    /// The last "We caught up", shown as the done pill with Undo until `NudgeMotion.undoWindow` ends.
    @State private var done: DonePill?
    /// The friend whose page is open.
    @State private var opened: String?

    struct DonePill: Equatable {
        let made: FriendsStore.CaughtUp
        let name: String
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: NudgeSpace.m) {
                    SearchField("Search friends", text: $search)
                    if search.isEmpty {
                        HStack(spacing: NudgeSpace.s) {
                            FilterChip("Who needs you", selected: order == .whoNeedsYou) { order = .whoNeedsYou }
                            FilterChip("A to Z", selected: order == .aToZ) { order = .aToZ }
                        }
                    }
                    if let problem {
                        Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
                    }
                    content
                }
                .padding(.horizontal, NudgeSpace.page).padding(.top, NudgeSpace.s).padding(.bottom, NudgeSpace.xxl)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await store.load() }
            .overlay(alignment: .top) { donePill }
            // The list runs on under the action bar and the tabs, so rows show through their glass.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                GlassEffectContainer {
                    VStack(spacing: NudgeSpace.s) {
                        ActionBar()
                        TabBar(selection: $tab)
                    }
                }
                .padding(.horizontal, NudgeSpace.m)
            }
        }
        .background(NudgeColor.sky.ignoresSafeArea())
        // The keyboard covers the action bar and tabs rather than pushing them up over the list.
        .ignoresSafeArea(.keyboard)
        .task { await store.load() }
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
        .nudgeSheet(isPresented: sheetShown, detents: sheetDetents) {
            if let sheet { sheetView(sheet) }
        }
        .navigationDestination(item: $opened) { id in FriendPage(id: id, store: store, photos: photos) }
    }

    private var sheetShown: Binding<Bool> {
        Binding {
            sheet != nil
        } set: {
            if !$0 { sheet = nil }
        }
    }

    /// The done pill for the last "We caught up" (F7's pill, under the header): what you did, its stars and Undo.
    @ViewBuilder private var donePill: some View {
        if let done {
            Group {
                if done.made.earlier {
                    // Saved by an earlier try, whose Undo time has passed: the pill without Undo.
                    Toast(
                        done.made.kind.done(with: done.name), systemImage: done.made.kind.systemImage,
                        stars: done.made.stars > 0 ? done.made.stars : nil)
                } else {
                    DoneToast(.friend(done.made.kind, done.name), stars: done.made.stars > 0 ? done.made.stars : nil) {
                        undo(done)
                    }
                }
            }
            .id(done.made.changeId)
            .padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.s)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task {
                try? await Task.sleep(for: NudgeMotion.undoWindow)
                if !Task.isCancelled && self.done == done { withAnimation(NudgeMotion.settle) { self.done = nil } }
            }
        }
    }

    private func undo(_ shown: DonePill) {
        withAnimation(NudgeMotion.settle) { done = nil }
        Task {
            problem =
                await store.undo(shown.made)
                ? nil : "Couldn't undo catching up with \(shown.name). It's still saved."
        }
    }

    /// Only Remove is short enough for half height; the others list answers and open at full height.
    private var sheetDetents: Set<PresentationDetent> {
        if case .remove = sheet { [.medium, .large] } else { [.large] }
    }

    @ViewBuilder private func sheetView(_ shown: FriendSheet) -> some View {
        let close = { sheet = nil }
        switch shown {
        case .caughtUp(let friend):
            CaughtUpSheet(
                friend: friend, photo: photos.photo(for: friend.contactId), store: store,
                saved: { made in
                    problem = nil
                    withAnimation(NudgeMotion.settle) { done = DonePill(made: made, name: friend.name) }
                }, close: close)
        case .rhythm(let friend): RhythmSheet(friend: friend, store: store, close: close)
        case .edit(let friend): EditFriendSheet(friend: friend, store: store, photos: photos, close: close)
        // A new break waits inside a closed fold, like every break (from CodeRabbit).
        case .takeBreak(let friend):
            BreakSheet(friend: friend, store: store, taken: { breakShown = false }, close: close)
        case .remove(let friend): RemoveFriendSheet(friend: friend, store: store, close: close)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(countLine).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Text("Friends").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: NudgeSpace.s)
            HStack(spacing: NudgeSpace.s) {
                Chip(systemImage: "person.badge.plus", label: "Add a friend") { onAdd("") }
                Chip(systemImage: "gearshape", label: "Settings", action: onSettings)
            }
        }
        .padding(.horizontal, NudgeSpace.page).padding(.top, NudgeSpace.s)
    }

    /// "27 friends · 3 need you", or "Your people" until the list is read.
    private var countLine: String {
        guard case .loaded(let groups) = store.state else { return "Your people" }
        let total = groups.reduce(0) { $0 + $1.friends.count }
        let needing = groups.first { $0.kind == .needsYou }?.friends.count ?? 0
        let friends = total == 1 ? "1 friend" : "\(total) friends"
        return needing == 0 ? friends : "\(friends) · \(needing) need\(needing == 1 ? "s" : "") you"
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
                    ListHeader(
                        group.title, count: group.kind == .everyoneElse ? nil : group.friends.count,
                        dot: group.kind == .needsYou)
                    rows(group.friends, urgent: group.kind == .needsYou)
                }
            case .aToZ:
                let everyone = shown.flatMap(\.friends).sorted(by: Self.byName)
                ListHeader("A to Z", count: everyone.count)
                rows(everyone, urgent: false)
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
        if breakShown { rows(order == .aToZ ? friends.sorted(by: Self.byName) : friends, urgent: false) }
    }

    /// Tapping a row opens the friend's page; holding it opens its menu (spec F2, flow 3).
    private func rows(_ friends: [FriendItem], urgent: Bool) -> some View {
        ForEach(friends) { friend in
            FriendRow(
                name: friend.name, fullName: friend.initialsName, photo: photos.photo(for: friend.contactId),
                status: friend.status, urgent: urgent, pips: friend.pips
            ) {
                opened = friend.id
            }
            .contextMenu {
                Button("Make a promise", systemImage: "calendar.badge.plus") { onPromise(friend) }
                Button("We caught up", systemImage: "checkmark") { sheet = .caughtUp(friend) }
                Button("Change rhythm", systemImage: "arrow.triangle.2.circlepath") { sheet = .rhythm(friend) }
                Button("Edit", systemImage: "pencil") { sheet = .edit(friend) }
                if friend.onBreak == nil {
                    Button("Take a break", systemImage: "moon.zzz") { sheet = .takeBreak(friend) }
                } else {
                    Button("End break", systemImage: "sun.max") {
                        Task {
                            problem =
                                await store.endBreak(friend.id)
                                ? nil : "Couldn't end the break with \(friend.name). Try again."
                        }
                    }
                }
                Button("Remove \(friend.name)", systemImage: "trash", role: .destructive) { sheet = .remove(friend) }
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
                rows(matches, urgent: false)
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
            Text("Who do you want to keep up with?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                .multilineTextAlignment(.center)
            Text("Add the people who matter most first. Just a name is enough.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
            NudgeButton("Add a friend", systemImage: "person.badge.plus", kind: .soft) { onAdd("") }.fixedSize()
        }
        .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl * 2).padding(.horizontal, NudgeSpace.l)
    }

    private var contactIds: [String] { store.all.compactMap(\.contactId) }

    private static func byName(_ a: FriendItem, _ b: FriendItem) -> Bool {
        a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}
