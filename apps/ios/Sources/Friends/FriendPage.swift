import NudgeUI
import SwiftUI

/// A friend's page (specs/003-friends, "A friend's page"; Tim, 2026-12-26: "The friends page looks good."): their face in
/// a sky, and a sheet over it that swipes up. On the sheet, in order: how it stands with them, four things to do, their
/// Rhythm, the numbers, what Nudge knows, your notes, what's coming up, what happened with them, their birthday, and Take
/// a break.
struct FriendPage: View {
    let id: String
    let store: FriendsStore
    let photos: ContactPhotos
    /// Everything that repeats, with anyone, as Coming up last read it: the page opens on this friend's, so nothing
    /// moves when their own is read.
    let repeating: [RepeatItem]
    let flame: FlameNow
    /// What's ahead with them, as Coming up last read it.
    var ahead: [ComingUpDay] = []
    /// Whose pills show here: Today's store, where what's opened from the page is saved.
    let today: TodayStore
    /// What a tap on the page opens over it.
    var opens = Opens()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// What repeats with this friend, once their own is read.
    @State private var theirs: [RepeatItem]?
    @State private var sheet: FriendSheet?
    /// A change that didn't go through, said under the section.
    @State private var problem: String?
    /// A choice tapped and still saving, shown at once, with the number of the tap that set it.
    @State private var birthdayNudges: Pending<Bool>?
    /// Counts taps, so a save clears its choice only when no later tap has changed it.
    @State private var taps = 0
    /// The last change sent. Each waits for the one before, so quick taps reach the server in the order tapped.
    @State private var saving: Task<Void, Never>?
    @State private var knows: FriendKnowsStore
    @State private var notes: FriendNotesStore
    @State private var history: FriendHistoryStore
    /// Taps on "13 of 16", each of which goes to the history.
    @State private var historyVisits = 0
    /// The page has waited long enough for what's still being read.
    @State private var waited = false
    /// The note a fact came from.
    @State private var opened: NotePageStore?
    /// The last note opened from here, once it's been left.
    @State private var left: String?
    /// Finding the note of the fact tapped last.
    @State private var finding: Task<Void, Never>?
    @State private var goingBack: Task<Void, Never>?
    @Environment(\.notePages) private var notePages
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        id: String, store: FriendsStore, photos: ContactPhotos, repeating: [RepeatItem], flame: FlameNow,
        ahead: [ComingUpDay] = [], today: TodayStore, opens: Opens = .init()
    ) {
        self.id = id
        self.store = store
        self.photos = photos
        self.repeating = repeating
        self.flame = flame
        self.ahead = ahead
        self.today = today
        self.opens = opens
        _knows = State(initialValue: store.knows(id))
        _notes = State(initialValue: store.notes(id))
        _history = State(initialValue: store.history(id))
    }

    var body: some View {
        // Not a Group: what's below has to outlive the friend, to go back to Friends when they're gone.
        ZStack {
            if let friend = store.all.first(where: { $0.id == id }) {
                FriendSkyPage(
                    first: friend.firstName, last: friend.lastName, initialsName: friend.initialsName,
                    photo: photos.photo(for: friend.contactId), back: { dismiss() }
                ) {
                    more(friend)
                } sheet: {
                    ScrollViewReader { page in
                        VStack(alignment: .leading, spacing: NudgeSpace.m) { parts(friend, page) }
                            .padding(.horizontal, NudgeSpace.l).padding(.bottom, NudgeSpace.xxl)
                    }
                }
            }
        }
        // One under the other, below the two buttons, so none covers another or the way back.
        .overlay(alignment: .top) {
            VStack(spacing: NudgeSpace.s) {
                // "Caught up" from here or from Friends, with Undo: the store keeps it, so leaving the page doesn't.
                if let pill = store.pill {
                    pill.padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.s)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                WontUsePill(store: knows.wontUse).padding(.horizontal, NudgeSpace.l)
                // What a promise or reminder opened from here did: the tabs draw theirs under this page.
                if let pill = today.pill {
                    TodayPill(pill: pill, store: today).padding(.horizontal, NudgeSpace.l)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.top, NudgeSpace.xxl + NudgeSpace.l)
            .animation(NudgeMotion.settle, value: store.done)
            .animation(NudgeMotion.settle, value: knows.wontUse.pill)
            .animation(NudgeMotion.settle, value: today.pill?.id)
        }
        .toolbar(.hidden, for: .navigationBar)
        // Read again whenever your notes change: back from one, its last words are saved a moment later. And when Friends
        // is, so a page left open with no connection catches up.
        .task(id: opened == nil ? NotesRead(list: notePages?.list.state, friendsRead: store.readShown) : nil) {
            guard opened == nil else { return }
            await knows.load()
            await notes.load()
        }
        .onChange(of: opened) { old, now in left = now == nil ? old?.id : nil }
        .onChange(of: left.map { notePages?.speaks(of: $0) ?? false } ?? false) { _, speaks in
            guard speaks else { return }
            notePages?.chrome.select(.notes)
            dismiss()
        }
        .onDisappear {
            finding?.cancel()
            goingBack?.cancel()
            notePages?.chrome.boxWaits = false
        }
        .navigationDestination(item: $opened) { note in
            notePages?.page(note, friends: store, photos: photos)
        }
        // Gone from the list (removed here or elsewhere): back to Friends.
        .onChange(of: store.all.contains { $0.id == id }) { _, here in if !here { dismiss() } }
        .nudgeSheet(
            isPresented: Binding {
                sheet != nil
            } set: {
                if !$0 { sheet = nil }
            }
        ) {
            if let sheet { sheetView(sheet) }
        }
    }

    /// "Caught up" was saved from this page.
    func caughtUp(_ made: FriendsStore.CaughtUp, with name: String) {
        problem = nil
        withAnimation(NudgeMotion.settle) { store.show(made, with: name) }
    }

    @ViewBuilder private func parts(_ friend: FriendItem, _ page: ScrollViewProxy) -> some View {
        let name = plainName(friend.name)
        // Each part waits for the ones above it, or they'd push it down under your finger as they come in.
        let showsNotes = knows.isAnswered && notes.isAnswered || waited
        let showsHistory = showsNotes && (history.isAnswered || waited)
        standing(friend)
            // Read again when Nudge comes back to the front: "Next: today" is only true for a day.
            .task(id: scenePhase) {
                if scenePhase == .active, let read = await store.repeats(with: id) { theirs = read }
            }
            .task {
                try? await Task.sleep(for: .seconds(2))
                await knows.openSaved()
                await notes.openSaved()
                await history.openSaved()
                waited = true
            }
            // Read again when Nudge comes back to the front, and when anything about them changed.
            .task(id: HistoryRead(isActive: scenePhase == .active, friend: friend, friendsRead: store.readShown)) {
                if scenePhase == .active { await history.load() }
            }
        actions(friend)
        // Said here, beside what was tapped: the end of the page is far below.
        // An Undo that didn't go through is said by the store.
        if let problem = problem ?? store.problem {
            Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
        }
        SettingsGroup {
            SettingsRow(
                "Rhythm", subtitle: friend.nextRhythm.map { "\(RhythmLine.often($0)) after your next catch-up" },
                value: friend.rhythmDays.map(Rhythm.words) ?? "None"
            ) { sheet = .rhythm(friend) }
            let hopes = friend.hopes.map(\.withFriend).joined(separator: ", ")
            SettingsRow(
                "What you'd like", subtitle: hopes.isEmpty ? nil : hopes, value: hopes.isEmpty ? "None" : nil
            ) { sheet = .hopes(friend) }
            // The answers are what the row says, so VoiceOver reads them with hints off too.
            .accessibilityValue(hopes.isEmpty ? "None" : hopes)
            .accessibilityHint("")
        }
        if friend.onTime != nil || friend.stars != nil {
            FriendNumbers(
                name: name, onTime: friend.onTime.map { ($0.good, $0.of) }, stars: friend.stars,
                showsHistory: showsHistory && !history.items.isEmpty ? { goToHistory(page) } : nil)
        }
        whatNudgeKnows(friend)
        if showsNotes {
            FriendNotes(notes: notes, chips: NoteChips(friends: store, photos: photos)) {
                opened = notePages?.list.page($0)
            }
            FriendAhead(name: name, days: ahead, photos: photos, friend: friend, opens: opens)
            RepeatingWithFriend(
                friend: friend, repeats: theirs ?? repeating.filter { $0.friendIds.contains(id) },
                store: store, photos: photos)
            if showsHistory {
                FriendHistory(name: name, history: history, visits: historyVisits)
                    .friendPageStop(Self.historyStop)
                birthday(friend)
                takeABreak(friend)
            }
        }
    }

    private static let historyStop = "With them"

    /// From "13 of 16" to everything it counts, late and missed ones too.
    private func goToHistory(_ page: ScrollViewProxy) {
        historyVisits += 1
        // "Last 90 days", today included.
        goingBack?.cancel()
        goingBack = Task { await history.readBack(to: LocalDay.adding(-89, to: NudgeDay.of(.now))) }
        withAnimation(reduceMotion ? nil : NudgeMotion.settle) { page.scrollTo(Self.historyStop, anchor: .top) }
    }

    private func standing(_ friend: FriendItem) -> some View {
        HStack(spacing: NudgeSpace.s) {
            if let tag = friend.standing?.tag { FriendTag(tag) }
            if let line = friend.pageLine {
                Text(line).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .frame(maxWidth: .infinity).padding(.bottom, NudgeSpace.xs).accessibilityElement(children: .combine)
    }

    private func actions(_ friend: FriendItem) -> some View {
        FriendActions([
            .init("Caught up", systemImage: "checkmark", label: "Caught up with them") { sheet = .caughtUp(friend) },
            .init("Promise", systemImage: "calendar.badge.plus", label: "New promise") { opens.newPromise(friend) },
            .init("Reminder", systemImage: "bell", label: "New reminder") { opens.newReminder(friend) },
            .init("Note", systemImage: "square.and.pencil", label: "New note") {
                opened = notePages?.list.newPage(starter: "\(plainName(friend.name)) ")
            },
        ])
    }

    private func more(_ friend: FriendItem) -> some View {
        let name = plainName(friend.name)
        return Menu {
            Button("Edit \(name)", systemImage: "pencil") { sheet = .edit(friend) }
            if let contactId = friend.contactId, photos.hasPhoto(contactId) {
                let initials = photos.showsInitials.contains(contactId)
                Button(
                    initials ? "Show photo" : "Show initials",
                    systemImage: initials ? "person.crop.circle" : "textformat"
                ) { photos.show(initials: !initials, for: contactId) }
            }
            Button("Remove \(name)", systemImage: "trash", role: .destructive) { sheet = .remove(friend) }
        } label: {
            Chip(systemImage: "ellipsis", label: "More about \(name)")
        }
        .buttonStyle(.plain)
    }

    private func birthday(_ friend: FriendItem) -> some View {
        SettingsGroup {
            if let line = NudgesAbout.birthdayLine(friend) {
                SettingsSwitchRow(
                    "Birthday nudges", subtitle: line,
                    isOn: setting($birthdayNudges, \.birthdayNudges, of: friend) { .init(birthdayNudges: $0) })
            } else {
                SettingsRow(
                    "Add \(plainName(friend.name))'s birthday",
                    subtitle: "Nudge suggests planning something a week before, and saying happy birthday on the day."
                ) { sheet = .edit(friend) }
            }
        }
    }

    private func takeABreak(_ friend: FriendItem) -> some View {
        let name = plainName(friend.name)
        return SettingsGroup {
            if friend.onBreak == nil {
                SettingsRow(
                    "Take a break from \(name)",
                    subtitle: FlameWarning.words(for: friend, flame: flame)
                        ?? "No nudges about \(name) for a while, and no catching up due. Nothing is lost."
                ) { sheet = .takeBreak(friend) }
            } else {
                SettingsRow("End the break with \(name)", subtitle: friend.breakLine, style: .signOut) {
                    Task { problem = await store.endBreak(id) ? nil : "Couldn't end the break. Try again." }
                }
            }
        }
    }

    /// Nothing shows until it's read.
    private func whatNudgeKnows(_ friend: FriendItem) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            if knows.hasLoaded && knows.items.isEmpty {
                SettingsGroup {
                    SettingsRow(
                        "Tell Nudge something about \(plainName(friend.name))",
                        subtitle: "A job, a birthday, a food they can't eat"
                    ) { act(.tellMore, on: friend) }
                }
            } else if knows.hasLoaded {
                NudgeKnows(name: plainName(friend.name), items: knows.items, lineCount: 0, first: 2) {
                    act($0, on: friend)
                }
            }
            if let problem = knows.problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
                    .fixedSize(horizontal: false, vertical: true)
                if !knows.hasLoaded {
                    Button("Try again") { Task { await knows.load() } }.font(NudgeFont.button)
                        .foregroundStyle(NudgeColor.ink).frame(minHeight: 44)
                }
            }
        }
        .animation(NudgeMotion.settle, value: knows.items.map(\.id))
    }

    private func act(_ action: NudgeKnowsAction, on friend: FriendItem) {
        switch action {
        case .openLine(let id):
            finding?.cancel()
            finding = Task {
                guard let note = await knows.note(of: id), !Task.isCancelled else { return }
                opened = notePages?.list.page(note)
            }
        case .remove(let id): Task { await knows.remove(id) }
        case .tellMore:
            openBox(for: plainName(friend.name))
            dismiss()
        case .openLines: break
        }
    }

    /// The box on the tabs opens with their name typed, as this page slides away over it. Its keyboard comes once the
    /// page has gone.
    private func openBox(for name: String) {
        guard let chrome = notePages?.chrome else { return }
        // Words typed there and not sent yet stay.
        if chrome.draft.isEmpty { chrome.draft = "\(name) " }
        chrome.boxWaits = true
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) {
            chrome.trayOpen = false
            chrome.boxOpen = true
        }
    }

    /// A choice saved as soon as it's tapped: shown at once, and back as it was if the server said no. A saved choice
    /// stays shown even if reading the list again fails.
    private func setting<Value: Equatable>(
        _ pending: Binding<Pending<Value>?>, _ key: KeyPath<FriendItem, Value>, of friend: FriendItem,
        change: @escaping (Value) -> FriendsStore.Change
    ) -> Binding<Value> {
        let saved = { (store.all.first { $0.id == id } ?? friend)[keyPath: key] }
        return Binding {
            pending.wrappedValue?.value ?? saved()
        } set: { value in
            guard value != (pending.wrappedValue?.value ?? saved()) else { return }
            taps += 1
            let tap = taps
            pending.wrappedValue = Pending(value: value, tap: tap)
            let before = saving
            saving = Task {
                await before?.value
                let made = await store.change(id, change(value))
                problem = made ? nil : "Couldn't save that. Try again."
                guard pending.wrappedValue?.tap == tap else { return }
                if !made || saved() == value { pending.wrappedValue = nil }
            }
        }
    }

    @ViewBuilder private func sheetView(_ shown: FriendSheet) -> some View {
        let close = { sheet = nil }
        switch shown {
        case .rhythm(let friend): RhythmSheet(friend: friend, store: store, flame: flame, close: close)
        case .hopes(let friend): HopesSheet(friend: friend, store: store, close: close)
        case .edit(let friend): EditFriendSheet(friend: friend, store: store, photos: photos, close: close)
        case .takeBreak(let friend): BreakSheet(friend: friend, store: store, flame: flame, close: close)
        case .caughtUp(let friend):
            CaughtUpSheet(
                friend: friend, store: store, board: today, photos: photos,
                saved: { caughtUp($0, with: plainName(friend.name)) }, close: close)
        case .remove(let friend): RemoveFriendSheet(friend: friend, store: store, flame: flame, close: close)
        }
    }
}
