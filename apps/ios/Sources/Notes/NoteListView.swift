import NudgeUI
import SwiftUI

/// The Notes tab as one running list (spec 015; board "Notes, every step", approved 2026-12-23): every note, newest first,
/// under the day it was written. New note in the bottom bar writes one, and search beside it shows the lines it finds in the
/// list's place.
struct NoteListView: View {
    @Bindable var store: NoteListStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Opens a new note that starts with these words: an example tapped, the first time.
    let write: (String) -> Void
    let onOpen: (Note) -> Void
    /// Opens a note with the keyboard up.
    let onEdit: (Note) -> Void

    @Environment(ChromeState.self) private var chrome
    /// Notes is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    /// The note whose Delete a swipe uncovered.
    @State private var uncovered: String?

    /// Reading a found note, to open it.
    @State private var opening: Task<Void, Never>?

    /// What's typed in search at the bottom (spec 009). Only the tab showing searches.
    private var typed: String { shown ? NoteSearch.words(chrome.searchText) : "" }

    /// The first time's examples, about your own friends (Tim, 2026-12-31). With fewer than three, made-up names you
    /// don't know anyone by fill in.
    static func examples(_ friends: [FriendItem]) -> [(words: String, friend: FriendItem?)] {
        let known = Set(friends.map { plainName($0.firstName) })
        let madeUp = ["Noah", "Priya", "Mom"].filter { !known.contains($0) }
        let who: [(name: String, friend: FriendItem?)] =
            friends.prefix(3).map { (plainName($0.name), $0) } + madeUp.map { ($0, nil) }
        let what = [
            "has an interview on Tuesday, then morning buns at Tartine",
            "loves the tea leaf salad at Burma Superstar",
            "wants to see the sea lions at Pier 39",
        ]
        return zip(who, what).map { ("\($0.name) \($1)", $0.friend) }
    }

    var body: some View {
        ListPage(tab: .notes, toTop: chrome.notesAdded) {
            Group { if typed.isEmpty { list } else { found } }
                // "Couldn't save your note" stays until it's saved, so everything starts under it.
                .padding(.top, store.unsaved.isEmpty ? 0 : NudgeChrome.underHeader)
                .animation(NudgeMotion.settle, value: store.unsaved.isEmpty)
        }
        .onChange(of: typed) {
            uncovered = nil
            opening?.cancel()
        }
        .task(id: typed) {
            guard !typed.isEmpty else { return store.search.clear() }
            // A moment after the last letter.
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await store.search.search(typed) }
        }
        // A found note changed or deleted on its page.
        .onChange(of: store.changes) {
            if !typed.isEmpty, store.showing == nil { Task { await store.search.search(typed) } }
        }
        // Only once it scrolls: a finger merely down on the list may be on its way to Delete.
        .onScrollPhaseChange { _, phase in if phase == .interacting { uncovered = nil } }
        // Read whole, so a note changed or brought back elsewhere shows, however far down it is.
        .refreshable {
            await store.sendUnsent()
            await store.load(whole: true)
            if !typed.isEmpty { await store.search.search(typed) }
        }
        // Read again each time the tab shows: a note saved from the chat or another phone shows up.
        .onChange(of: shown) { _, shown in
            uncovered = nil
            guard shown else { return }
            Task {
                await store.sendUnsent()
                await store.load()
            }
        }
    }

    private var found: some View {
        NoteSearchResults(search: store.search, chips: NoteChips(friends: friends, photos: photos)) { line in
            chrome.searchTyping = false
            // One at a time, and only while these results show: a note further back is read first.
            opening?.cancel()
            opening = Task {
                if let note = await store.note(line.noteId), !Task.isCancelled { onOpen(note) }
            }
        }
    }

    @ViewBuilder private var list: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            tryAgain("Couldn't load your notes.") { await store.load() }.padding(.top, NudgeSpace.xxl)
        case .loaded where store.isFirstTime:
            let examples = Self.examples(friends.all)
            let contactIds = examples.compactMap(\.friend?.contactId)
            let chips = NoteChips(friends: friends, photos: photos)
            NoteExamples(examples.map { ($0.words, $0.friend.map(chips.person)) }, use: write)
                .padding(.top, NudgeSpace.xl)
                .task(id: contactIds) { await photos.load(contactIds) }
        case .loaded(let list):
            notes(list)
        }
    }

    private func notes(_ list: NoteListStore.Notes) -> some View {
        let chips = NoteChips(friends: friends, photos: photos)
        // Lazy, so the spinner at the end reads older notes only once it scrolls into view.
        return LazyVStack(alignment: .leading, spacing: NudgeSpace.l) {
            ForEach(NoteDays.days(list.notes)) { day in
                let written = NoteDays.label(day.id, today: NudgeDay.of(.now))
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    NoteDayLabel(written)
                    SettingsGroup {
                        ForEach(day.notes) { note in
                            NoteListRow(
                                day: written, lines: note.lines.map(\.text), tags: chips.tags(note.lines),
                                dates: chips.dates(note.lines), cardEdge: NudgeSpace.l,
                                uncovered: Binding {
                                    uncovered == note.id
                                } set: { now in
                                    if now { uncovered = note.id } else if uncovered == note.id { uncovered = nil }
                                }
                            ) {
                                // With a Delete uncovered, a tap on any note only covers it again.
                                if uncovered == nil { onOpen(note) } else { uncovered = nil }
                            } open: {
                                uncovered = nil
                                onOpen(note)
                            } edit: {
                                uncovered = nil
                                onEdit(note)
                            } delete: {
                                uncovered = nil
                                await store.delete(note)
                            }
                            .growsNote(note.id, edge: NudgeSpace.l, corner: NudgeRadius.row)
                            .transition(NudgeMotion.makingRoom)
                        }
                    }
                    // A row swiped away slides inside the card.
                    .clipShape(RoundedRectangle(cornerRadius: NudgeRadius.row))
                }
                .transition(NudgeMotion.makingRoom)
            }
            if list.more, store.moreFailed {
                tryAgain("Couldn't load older notes.") { await store.loadMore() }
            } else if list.more {
                ProgressView().frame(maxWidth: .infinity).task(id: list.notes.last?.id) { await store.loadMore() }
            }
        }
        .animation(NudgeMotion.settle, value: list.notes)
    }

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
    struct Day<Item: Equatable>: Identifiable, Equatable {
        /// YYYY-MM-DD.
        let id: String
        /// The notes, or search's lines.
        var notes: [Item]
    }

    static func days(_ notes: [Note]) -> [Day<Note>] { days(notes, on: \.day) }

    static func days<Item: Equatable>(_ items: [Item], on day: KeyPath<Item, String>) -> [Day<Item>] {
        items.reduce(into: []) { days, item in
            if days.last?.id == item[keyPath: day] {
                days[days.count - 1].notes.append(item)
            } else {
                days.append(Day(id: item[keyPath: day], notes: [item]))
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
