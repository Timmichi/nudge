import NudgeUI
import SwiftUI

/// A friend's page (spec "Screens" 2, board "Exploring · F5 nudges about a friend", DECIDED 2026-12-12): for now their
/// face, name, pips and status line, then "Nudges about Noah": what a nudge is, then Rhythm, Nudges a day, Birthday
/// nudges and Take a break, each with one plain sentence. Under them, What Nudge knows about them (spec 015; frames
/// `Friend/about · What Nudge knows`), with the lines tagged to them. The rest of the board's page (the avatar, stars
/// together, the Now and About tabs) comes with the features that fill it.
struct FriendPage: View {
    let id: String
    let store: FriendsStore
    let photos: ContactPhotos
    @Environment(\.dismiss) private var dismiss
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
    /// Notes, for What Nudge knows and the friend's lines; set once on the NavigationStack.
    @Environment(NotesStore.self) private var notes: NotesStore?
    /// The bottom's box, for "Tell Nudge something about Noah".
    @Environment(ChromeState.self) private var chrome: ChromeState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var knows: FriendKnowsStore?
    /// The line a fact came from, opened from ↗.
    @State private var opened: OpenNote?
    /// "Notes about Noah".
    @State private var linesShown = false

    var body: some View {
        ScrollView {
            if let friend = store.all.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: NudgeSpace.m) {
                    header(friend)
                    nudgesAbout(friend)
                    // Last, so the card arriving after the page opens never pushes the settings above it down.
                    if let knows { whatNudgeKnows(friend, knows) }
                }
                .padding(.horizontal, NudgeSpace.page).padding(.bottom, NudgeSpace.xxl)
            }
        }
        .nudgeSoftPage()
        .toolbar(.hidden, for: .navigationBar)
        // Gone from the list (removed here or elsewhere): back to Friends.
        .onChange(of: store.all.contains { $0.id == id }) { _, here in if !here { dismiss() } }
        .task {
            if knows == nil { knows = notes?.knows(id) }
            await knows?.load()
        }
        // Back from a note or the friend's lines: a fact added, changed or removed there shows here.
        .onChange(of: opened == nil && !linesShown) { _, back in if back { Task { await knows?.load() } } }
        .navigationDestination(item: $opened) { open in
            if let notes {
                NotePageView(store: notes.page(open.day), friends: store, photos: photos, at: open.line) { page in
                    await notes.left(page)
                }
            }
        }
        .navigationDestination(isPresented: $linesShown) {
            if let notes, let friend = store.all.first(where: { $0.id == id }) {
                FriendNotesView(friend: friend, notes: notes, friends: store, photos: photos)
            }
        }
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

    private func header(_ friend: FriendItem) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            HStack {
                Chip(systemImage: "chevron.left", label: "Friends") { dismiss() }
                Spacer()
                Chip(systemImage: "ellipsis", label: "Edit \(plainName(friend.name))") { sheet = .edit(friend) }
            }
            HStack(spacing: NudgeSpace.m) {
                FriendFace(name: friend.initialsName, photo: photos.photo(for: friend.contactId), size: 64)
                VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                    Text(friend.name).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Pips(friend.pips)
                    Text(friend.status).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
            }
        }
        .padding(.top, NudgeSpace.s)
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
                SettingsRow(NudgesAbout.rhythmTitle(friend), subtitle: NudgesAbout.rhythmLine(friend)) {
                    sheet = .rhythm(friend)
                }
                SettingsChoiceRow(
                    "Nudges a day",
                    subtitle: "At most this many about \(name) on one day. When it's time to catch up with \(name), "
                        + "that nudge always shows.",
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
                if friend.onBreak == nil {
                    SettingsRow(
                        "Take a break from \(name)",
                        subtitle: "No nudges about \(name) for a while, and no catching up due. Nothing is lost."
                    ) { sheet = .takeBreak(friend) }
                } else {
                    SettingsRow("End the break with \(name)", subtitle: friend.status, style: .signOut) {
                        Task { problem = await store.endBreak(id) ? nil : "Couldn't end the break. Try again." }
                    }
                }
            }
            if let problem { Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger) }
        }
    }

    /// What Nudge knows about them, and the way to their lines. Nothing shows until it's read, then the card comes in
    /// under the settings.
    @ViewBuilder private func whatNudgeKnows(_ friend: FriendItem, _ knows: FriendKnowsStore) -> some View {
        // The lines on the first page (up to 50) until the server sends an exact count (spec 015, Later).
        if case .loaded(_, _, let lines, _) = knows.state {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                NudgeKnows(name: plainName(friend.name), items: knows.items, lineCount: lines) {
                    action in
                    act(action, friend: friend, knows: knows)
                }
                if let problem = knows.problem {
                    Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
                }
            }
            .padding(.top, NudgeSpace.s)
        }
    }

    private func act(_ action: NudgeKnowsAction, friend: FriendItem, knows: FriendKnowsStore) {
        switch action {
        case .openLine(let id):
            guard let fact = knows.fact(id) else { return }
            opened = OpenNote(day: fact.day, line: fact.lineId)
        case .remove(let id):
            Task { await knows.remove(id) }
        case .openLines:
            linesShown = true
        case .tellMore:
            // Back to the list, with the box open and the name typed, ready for the rest.
            dismiss()
            guard let chrome else { return }
            chrome.draft = "\(plainName(friend.name)) "
            withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) {
                chrome.trayOpen = false
                chrome.boxOpen = true
            }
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
        case .rhythm(let friend): RhythmSheet(friend: friend, store: store, close: close)
        case .edit(let friend): EditFriendSheet(friend: friend, store: store, photos: photos, close: close)
        case .takeBreak(let friend): BreakSheet(friend: friend, store: store, taken: {}, close: close)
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

    /// "The longest you want to go without catching up with Noah. Noah is due Mon Dec 21." A rhythm waiting for the
    /// next catch-up adds "Monthly after your next catch-up." Never "he" or "she": the app doesn't know.
    static func rhythmLine(_ friend: FriendItem) -> String {
        let name = plainName(friend.name)
        guard friend.rhythmDays != nil else { return "No rhythm nudges for \(name)." }
        var line = "The longest you want to go without catching up with \(name)."
        if let due = friend.rhythmDueOn { line += " \(name) is due \(RhythmLine.day(due))." }
        if let next = friend.nextRhythm { line += " \(RhythmLine.often(next)) after your next catch-up." }
        return line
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

/// A choice on the friend's page still saving.
struct Pending<Value> {
    let value: Value
    let tap: Int
}
