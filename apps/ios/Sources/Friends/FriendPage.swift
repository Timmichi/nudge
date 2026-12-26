import NudgeUI
import SwiftUI

/// A friend's page (spec "Screens" 2; board "Flame rules, every step · Leo's page"): their face, name and tag, how often
/// and how late, what's on time and the stars with them, their Rhythm, what happened with them, and at the end Take a
/// break. Between them, what repeats with them and "Nudges about Noah" (board "Exploring · F5 nudges about a friend",
/// DECIDED 2026-12-12): what a nudge is, then Nudges a day and Birthday nudges. Under it all, What Nudge knows about
/// them (spec 015; board "Friend/about · What Nudge knows").
struct FriendPage: View {
    let id: String
    let store: FriendsStore
    let photos: ContactPhotos
    /// Everything that repeats, with anyone, as Coming up last read it: the page opens on this friend's, so nothing
    /// moves when their own is read.
    let repeating: [RepeatItem]
    let flame: FlameNow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// What repeats with this friend, once their own is read.
    @State private var theirs: [RepeatItem]?
    @State private var sheet: FriendSheet?
    /// A change that didn't go through, said under the section.
    @State private var problem: String?
    /// A choice tapped and still saving, shown at once, with the number of the tap that set it.
    @State private var nudgesADay: Pending<Int>?
    @State private var birthdayNudges: Pending<Bool>?
    /// Counts taps, so a save clears its choice only when no later tap has changed it.
    @State private var taps = 0
    /// The last change sent. Each waits for the one before, so quick taps reach the server in the order tapped.
    @State private var saving: Task<Void, Never>?
    @State private var knows: FriendKnowsStore
    @State private var history: FriendHistoryStore
    /// What's under their history has waited long enough for it.
    @State private var waitedForHistory = false
    /// The note a fact came from.
    @State private var opened: NotePageStore?
    /// The last note opened from here, once it's been left.
    @State private var left: String?
    /// Finding the note of the fact tapped last.
    @State private var finding: Task<Void, Never>?
    @Environment(\.notePages) private var notePages
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(id: String, store: FriendsStore, photos: ContactPhotos, repeating: [RepeatItem], flame: FlameNow) {
        self.id = id
        self.store = store
        self.photos = photos
        self.repeating = repeating
        self.flame = flame
        _knows = State(initialValue: store.knows(id))
        _history = State(initialValue: store.history(id))
    }

    var body: some View {
        ScrollView {
            if let friend = store.all.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: NudgeSpace.m) {
                    // Read again when Nudge comes back to the front: "Next: today" is only true for a day.
                    header(friend).task(id: scenePhase) {
                        if scenePhase == .active, let read = await store.repeats(with: id) { theirs = read }
                    }
                    if friend.onTime != nil || friend.stars != nil {
                        FriendNumbers(
                            name: plainName(friend.name), onTime: friend.onTime.map { ($0.good, $0.of) },
                            stars: friend.stars)
                    }
                    SettingsGroup {
                        SettingsRow(
                            NudgesAbout.rhythmTitle(friend),
                            subtitle: NudgesAbout.rhythmLine(friend, today: flame.today)
                        ) { sheet = .rhythm(friend) }
                    }
                    .task {
                        try? await Task.sleep(for: .seconds(2))
                        waitedForHistory = true
                    }
                    // Read again when Nudge comes back to the front, and when anything about them changed.
                    .task(id: HistoryRead(isActive: scenePhase == .active, friend: friend)) {
                        if scenePhase == .active { await history.load() }
                    }
                    FriendHistory(name: plainName(friend.name), history: history)
                    // Not before their history is in, or it would push these down under your finger.
                    if history.isAnswered || waitedForHistory { underHistory(friend) }
                }
                .padding(.horizontal, NudgeSpace.page).padding(.bottom, NudgeSpace.xxl)
            }
        }
        // Too tall for the bar with larger text, so there it covers the top of the page.
        .wontUsePill(knows.wontUse, inPlace: false, shown: !WontUse.fitsBar(typeSize))
        .pageBar(side: NudgeSpace.page, top: NudgeSpace.s, bottom: NudgeSpace.l) {
            if let friend = store.all.first(where: { $0.id == id }) {
                Chip(systemImage: "chevron.left", label: "Friends") { dismiss() }
                HStack {
                    Spacer()
                    Chip(systemImage: "ellipsis", label: "Edit \(plainName(friend.name))") { sheet = .edit(friend) }
                }
                .wontUsePill(knows.wontUse, inPlace: true, shown: WontUse.fitsBar(typeSize))
            }
        }
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        // Read again whenever your notes change: back from one, its last words are saved a moment later.
        .task(id: opened == nil ? notePages?.list.state : nil) { if opened == nil { await knows.load() } }
        .onChange(of: opened) { old, now in left = now == nil ? old?.id : nil }
        .onChange(of: left.map { notePages?.speaks(of: $0) ?? false } ?? false) { _, speaks in
            guard speaks else { return }
            notePages?.chrome.select(.notes)
            dismiss()
        }
        .onDisappear {
            finding?.cancel()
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

    @ViewBuilder private func underHistory(_ friend: FriendItem) -> some View {
        // With Coming up not read yet, this comes in late, with no animation: fading in over what it pushes down, the
        // words of both showed on top of each other.
        RepeatingWithFriend(
            friend: friend, repeats: theirs ?? repeating.filter { $0.friendIds.contains(id) },
            store: store, photos: photos)
        nudgesAbout(friend)
        takeABreak(friend)
        if let problem {
            Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
        }
        // Last, so it never pushes the settings down when it comes in after them.
        whatNudgeKnows(friend)
    }

    private func header(_ friend: FriendItem) -> some View {
        HStack(spacing: NudgeSpace.m) {
            FriendFace(name: friend.initialsName, photo: photos.photo(for: friend.contactId), size: 64)
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                // The tag beside the name, or under it when the name needs the room.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NudgeSpace.m) { nameAndTag(friend).lineLimit(1) }
                    VStack(alignment: .leading, spacing: NudgeSpace.xs) { nameAndTag(friend) }
                }
                Text(friend.pageLine).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
        }
    }

    @ViewBuilder private func nameAndTag(_ friend: FriendItem) -> some View {
        Text(friend.name).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink).accessibilityAddTraits(.isHeader)
        if let tag = friend.standing?.tag { FriendTag(tag) }
    }

    private func nudgesAbout(_ friend: FriendItem) -> some View {
        let name = plainName(friend.name)
        return VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text("Nudges about \(name)").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                .accessibilityAddTraits(.isHeader)
            Text(
                "Nudges are Nudge's ideas for keeping up with \(name), like \u{201C}Ask how the new job is going\u{201D}. "
                    + "Each one shows up on Today as a bubble."
            )
            .font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.inkSoft)
            SettingsGroup {
                SettingsChoiceRow(
                    "Nudges a day",
                    subtitle: "At most this many about \(name) on one day. On \(name)'s due day, "
                        + "\u{201C}Catch up with \(name)\u{201D} always shows.",
                    options: [(1, "1"), (2, "2"), (3, "3")],
                    selection: setting($nudgesADay, \.nudgesADay, of: friend) { .init(nudgesADay: $0) })
                if let line = NudgesAbout.birthdayLine(friend) {
                    // The board's switch. NudgeUI has no switch row yet, so this is the system switch in the chosen colour (flagged
                    // for Tim in the PR).
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle(
                            "Birthday nudges",
                            isOn: setting($birthdayNudges, \.birthdayNudges, of: friend) { .init(birthdayNudges: $0) }
                        )
                        .font(NudgeFont.settingsTitle).foregroundStyle(NudgeColor.ink).tint(NudgeColor.night)
                        Text(line).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.inkSoft)
                    }
                    .padding(.vertical, NudgeSpace.m)
                } else {
                    SettingsRow(
                        "Add \(name)'s birthday",
                        subtitle:
                            "Nudge suggests planning something a week before, and saying happy birthday on the day."
                    ) { sheet = .edit(friend) }
                }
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
            if knows.hasLoaded {
                // The lines about them get their row once there's a page to open.
                NudgeKnows(name: plainName(friend.name), items: knows.items, lineCount: 0) { act($0, on: friend) }
            }
            if let problem = knows.problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
                if !knows.hasLoaded {
                    Button("Try again") { Task { await knows.load() } }.font(NudgeFont.button)
                        .foregroundStyle(NudgeColor.ink).frame(minHeight: 44)
                }
            }
        }
        .padding(.top, NudgeSpace.s)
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
        case .edit(let friend): EditFriendSheet(friend: friend, store: store, photos: photos, close: close)
        case .takeBreak(let friend): BreakSheet(friend: friend, store: store, flame: flame, close: close)
        case .caughtUp, .remove: EmptyView()
        }
    }
}

/// The words in "Nudges about Noah" that depend on the friend. The server works out every date.
enum NudgesAbout {
    /// "Rhythm · Every 2 weeks", or "Rhythm · None".
    static func rhythmTitle(_ friend: FriendItem) -> String {
        "Rhythm · \(friend.rhythmDays.map(Rhythm.words) ?? "None")"
    }

    /// "Leo was due Wed, Dec 30. Anything you do for Leo starts a new 2 weeks." A rhythm waiting for the next catch-up
    /// says that instead: "Monthly after your next catch-up." For a daily rhythm the next one is always tomorrow, so it
    /// says only that, or that they're due or late. On a break nothing is due, so it says what a rhythm is.
    /// Never "he" or "she": the app doesn't know.
    /// - Parameter today: the server's, to tell a due day that passed from one to come.
    static func rhythmLine(_ friend: FriendItem, today: String?) -> String {
        let name = plainName(friend.name)
        guard let rhythm = friend.rhythmDays else { return "No due days for \(name)." }
        let then =
            friend.nextRhythm.map { " \(RhythmLine.often($0)) after your next catch-up." }
            ?? (rhythm == 1 ? "" : " Anything you do for \(name) starts \(Rhythm.stretch(rhythm)).")
        guard let due = friend.rhythmDueOn else {
            return "The longest you want to go without catching up with \(name).\(then)"
        }
        guard let today, due <= today else {
            let again = rhythm == 1 && today.map { due == LocalDay.adding(1, to: $0) } == true
            return "\(name) is due \(again ? "again tomorrow" : FriendItem.day(due)).\(then)"
        }
        return due == today ? "\(name) is due today.\(then)" : "\(name) was due \(FriendItem.day(due)).\(then)"
    }

    /// "Noah's birthday is Mar 4. Nudge suggests planning something a week before, and saying happy birthday on the
    /// day." nil without a birthday.
    static func birthdayLine(_ friend: FriendItem) -> String? {
        guard let birthday = friend.birthday else { return nil }
        // A leap year, so Feb 29 has a day to name; only the month and day are shown.
        let day = String(format: "2000-%02d-%02d", birthday.month, birthday.day)
        let words = LocalDay.words(day, .dateTime.month(.abbreviated).day())
        return
            "\(plainName(friend.name))'s birthday is \(words). Nudge suggests planning something a week before, and saying "
            + "happy birthday on the day."
    }
}

/// What makes the page read what happened with them again.
private struct HistoryRead: Equatable {
    let isActive: Bool
    let friend: FriendItem
}

/// A choice on the friend's page still saving.
struct Pending<Value> {
    let value: Value
    let tap: Int
}
