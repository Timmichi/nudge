import NudgeUI
import SwiftUI

/// The Notes tab as one running list (spec 015, "One running list"; board "Notes as one list", approved 2026-12-22): a
/// box to write in, your friends' faces, then every note, newest first. A face shows only the notes about them.
struct NoteListView: View {
    @Bindable var store: NoteListStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// The mic's listening; nil in previews, where the mic does nothing.
    let speaking: Speaking?
    /// Says something in the pill at the top.
    let say: (String) -> Void
    let onOpen: (Note) -> Void

    @Environment(ChromeState.self) private var chrome
    /// Notes is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    @State private var spotted = NoteSpotted()
    /// The box is open. Follows `writing` in an animation of its own: the keyboard's focus changes without one.
    @State private var open = false
    @FocusState private var typing: Bool

    /// A whole note's room, as the server counts it.
    static let limit = TypedLimit(most: 20_000, counterFrom: 19_500)
    static let examples = [
        "Noah has an interview on Tuesday", "Priya can't eat peanuts", "Mom wants to see the lights",
    ]

    private var chips: NoteChips { NoteChips(friends: friends, photos: photos) }
    /// Being written in. Words not saved yet keep it open, so they're never out of sight.
    private var writing: Bool { typing || !store.text.allSatisfy(\.isWhitespace) }

    var body: some View {
        ListPage(tab: .notes, toTop: chrome.writingNote) {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                box
                if !open, !store.isFirstTime, !friends.all.isEmpty, store.isRead { faces }
                NoteDaysList(store: store, friends: friends, photos: photos) { example in
                    store.text = example
                    typing = true
                } onOpen: {
                    onOpen($0)
                }
                .equatable()
            }
        }
        .onChange(of: writing) { _, writing in withAnimation(NudgeMotion.settle) { open = writing } }
        .refreshable { await store.load() }
        // Read again each time the tab shows: a note saved from the chat or another phone shows up.
        .onChange(of: shown) { _, shown in
            if shown { Task { await store.load() } } else { putAway() }
        }
        // "＋ Note" on the box docked at the bottom.
        .onChange(of: chrome.writingNote) { _, writing in
            guard writing else { return }
            chrome.writingNote = false
            typing = true
        }
        // Saved: the keyboard goes, unless the next note was begun meanwhile.
        .onChange(of: store.saves) { if store.text.allSatisfy(\.isWhitespace) { typing = false } }
        .fullScreenCover(isPresented: $store.crisisShown) { CrisisScreen { store.crisisShown = false } }
    }

    // MARK: The box

    @ViewBuilder private var box: some View {
        if let speaking, speaking.listeningIn == .notes {
            ListeningBar(
                levels: speaking.levels, elapsed: speaking.elapsed, onSoftPage: true,
                cancel: { Task { await speaking.cancel(in: .notes) } }, finish: { Task { await speaking.finish() } })
        } else {
            let line = spotted.line(about: store.about)
            NoteBox(
                text: $store.text, prompt: prompt, open: open, typing: $typing, tags: chips.tags([line]),
                dates: chips.dates([line], most: 2), left: Self.limit.left(store.text), saving: store.writing,
                onSpeak: speak, onSave: { Task { await store.save() } }
            )
            .limited($store.text, to: Self.limit)
            .animation(NudgeMotion.settle, value: spotted)
            .task(id: store.text) {
                let text = store.text
                // A long paste takes a moment to look through, so not at every letter.
                if text.utf16.count > 2000 {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                }
                spotted = NoteSpotted(text, friends: friends.all, today: NudgeDay.of(.now))
            }
        }
    }

    private var prompt: String {
        guard let friend = friends.all.first(where: { $0.id == store.about }) else {
            return "What's new with your friends?"
        }
        return "What's new with \(plainName(friend.name))?"
    }

    private func speak() {
        guard let speaking else { return }
        typing = false
        let into = Speaking.Box(get: { store.text }, set: { store.text = $0 }, say: say)
        Task { await speaking.start(in: .notes, into: into) }
    }

    /// Notes is left: the keyboard goes, and a recording is thrown away. Words not saved yet stay in the box.
    private func putAway() {
        typing = false
        if let speaking { Task { await speaking.cancel(in: .notes) } }
    }

    private var faces: some View {
        FriendFilter(
            friends: friends.all.map { .init(id: $0.id, person: chips.person($0)) },
            picked: Binding {
                store.about
            } set: { friend in
                // Started at once, so the list changes in the tap's own animation.
                Task.immediate { await store.pick(friend) }
            }
        )
        // Away before the opening box reaches them, and back once it has closed.
        .transition(
            .asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)),
                removal: .opacity.animation(.easeOut(duration: 0.08)))
        )
        // Someone deleted can't stay picked.
        .onChange(of: friends.all.map(\.id)) { _, ids in
            if let about = store.about, !ids.contains(about) { Task { await store.pick(nil) } }
        }
    }
}

/// The notes under the box, by day. Its own view, so typing in the box doesn't draw every note again at each letter.
private struct NoteDaysList: View, Equatable {
    let store: NoteListStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// An example tapped, the first time.
    let use: (String) -> Void
    let onOpen: (Note) -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.store === b.store && a.friends === b.friends && a.photos === b.photos
    }

    private var chips: NoteChips { NoteChips(friends: friends, photos: photos) }

    var body: some View {
        // One friend's notes go before the next one's come in, in the same place.
        ZStack(alignment: .top) { list }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var list: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            tryAgain("Couldn't load your notes.") { await store.load() }.padding(.top, NudgeSpace.xxl)
        case .loaded(let list) where list.notes.isEmpty && !list.more:
            if store.isFirstTime {
                NoteExamples(NoteListView.examples, use: use)
                    .padding(.top, NudgeSpace.xl)
            } else if let friend = friends.all.first(where: { $0.id == store.about }) {
                Text("No notes about \(plainName(friend.name)) yet.").font(NudgeFont.text)
                    .foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: .infinity).padding(.top, NudgeSpace.xl)
            }
        case .loaded(let list):
            notes(list).id(store.about).transition(Self.makingRoom)
        }
    }

    private func notes(_ list: NoteListStore.Notes) -> some View {
        // Lazy, so the spinner at the end reads older notes only once it scrolls into view.
        LazyVStack(alignment: .leading, spacing: NudgeSpace.l) {
            ForEach(NoteDays.days(list.notes)) { day in
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    NoteDayLabel(NoteDays.label(day.id, today: NudgeDay.of(.now)))
                    SettingsGroup {
                        ForEach(day.notes) { note in
                            NoteRow(
                                words: note.lines.map(\.text).joined(separator: "\n"), tags: chips.tags(note.lines),
                                dates: chips.dates(note.lines)
                            ) { onOpen(note) }
                            .transition(Self.makingRoom)
                        }
                    }
                }
                .transition(Self.makingRoom)
            }
            if list.more, store.moreFailed {
                tryAgain("Couldn't load older notes.") { await store.loadMore() }
            } else if list.more {
                ProgressView().frame(maxWidth: .infinity).task(id: list.notes.last?.id) { await store.loadMore() }
            }
        }
        .animation(NudgeMotion.settle, value: list.notes)
    }

    /// A note comes in once those below have moved down, and goes before they move up, so words never cross words.
    /// A whole list does the same when another face is picked.
    private static let makingRoom = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.16)),
        removal: .opacity.animation(.easeOut(duration: 0.08)))

    private func tryAgain(_ words: String, _ read: @escaping () async -> Void) -> some View {
        VStack(spacing: NudgeSpace.m) {
            Text(words).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
            NudgeButton("Try again", kind: .outlined) { Task { await read() } }.fixedSize()
        }
        .frame(maxWidth: .infinity)
    }
}

/// The list's days: only labels over the notes written on them.
enum NoteDays {
    struct Day: Identifiable, Equatable {
        /// YYYY-MM-DD.
        let id: String
        var notes: [Note]
    }

    static func days(_ notes: [Note]) -> [Day] {
        notes.reduce(into: []) { days, note in
            if days.last?.id == note.day {
                days[days.count - 1].notes.append(note)
            } else {
                days.append(Day(id: note.day, notes: [note]))
            }
        }
    }

    /// "Today", "Sunday, Dec 20", and "Saturday, Dec 12, 2025" in another year.
    static func label(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        let sameYear = day.prefix(4) == today.prefix(4)
        return NotePage.Line.LineDate.format(day, sameYear ? "EEEE, MMM d" : "EEEE, MMM d, yyyy")
    }
}
