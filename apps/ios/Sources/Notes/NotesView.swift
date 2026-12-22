import NudgeUI
import SwiftUI

/// The Notes tab (spec 015, "What you can do" 1; frame `Notes/list`): today first, made on its first save, then your
/// days with a note, This week and then Earlier. Tapping one opens its page. Search at the bottom finds lines in every
/// note (spec 015, "What you can do" 5).
struct NotesView: View {
    let store: NotesStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Opens a day's page, at a line when one was tapped.
    let onOpen: (_ day: String, _ line: String?) -> Void
    /// Notes is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    @Environment(ChromeState.self) private var chrome

    /// What's typed in search at the bottom. Only the tab showing searches by it.
    private var search: String { shown ? chrome.searchText.trimmingCharacters(in: .whitespacesAndNewlines) : "" }

    var body: some View {
        ListPage(tab: .notes, pinned: { unsaved }) {
            if search.isEmpty { content } else { results }
        }
        .refreshable { await (search.isEmpty ? store.load() : store.found.load()) }
        // Read again each time the tab shows: a note saved from the chat or another phone shows up.
        .onChange(of: shown) { _, shown in if shown { Task { await store.load() } } }
        // A moment after typing stops, so a search isn't sent for every letter.
        .task(id: search) {
            guard !search.isEmpty else {
                store.found.clear()
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await store.search(search)
        }
    }

    /// Lines with every word typed, by day, newest first. The last answer stays while the next is on its way.
    @ViewBuilder private var results: some View {
        switch store.found.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't search your notes.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.found.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let days, _) where days.isEmpty:
            Text("No lines with \u{201C}\(search)\u{201D} in your notes.").font(NudgeFont.text)
                .foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let days, let more):
            FoundDays(days: days, more: more, store: store.found, matching: search) { day, line in
                // The keyboard goes down first: brought back over the list after the page, it hid the search field.
                chrome.searchTyping = false
                onOpen(day, line)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't load your notes.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let days, let more):
            let today = NotesStore.today()
            let written =
                days.first?.day == today ? days : [NoteDay(day: today, title: "", firstWords: "", faces: [])] + days
            let weekAgo = Self.day(daysBefore: 6, today)
            let thisWeek = written.filter { $0.day >= weekAgo }
            let earlier = written.filter { $0.day < weekAgo }
            // Lazy, so the spinner at the end reads older days only once it scrolls into view.
            LazyVStack(alignment: .leading, spacing: NudgeSpace.s) {
                ListHeader("This week")
                SettingsGroup { ForEach(thisWeek) { row($0, today: today) } }
                if !earlier.isEmpty {
                    ListHeader("Earlier")
                    SettingsGroup { ForEach(earlier) { row($0, today: today) } }
                }
                if more, store.moreFailed {
                    VStack(spacing: NudgeSpace.m) {
                        Text("Couldn't load older notes.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                        NudgeButton("Try again", kind: .outlined) { Task { await store.loadMore() } }.fixedSize()
                    }
                    .frame(maxWidth: .infinity).padding(.top, NudgeSpace.m)
                } else if more {
                    // At the end of the list: the next 30 days back.
                    ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.m)
                        .task(id: days.last?.day) { await store.loadMore() }
                }
            }
        }
    }

    /// A note just deleted, with Undo; or a page left before its words were saved: opening it gives them back, with its
    /// own Try again or Restore.
    @ViewBuilder private var unsaved: some View {
        if let deleted = store.deleted {
            Group {
                if deleted.undoFailed {
                    Button {
                        Task { await store.undoDelete() }
                    } label: {
                        Toast("Couldn't restore your note · Try again", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                } else {
                    Toast("Deleted", detail: "In Settings → Recently deleted for 30 days") {
                        Task { await store.undoDelete() }
                    }
                }
            }
            .id(deleted.id)
            .padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.s)
        } else if let page = store.unsaved.first {
            let day = LocalDay.words(page.day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            Toast(
                page.isToday ? "Couldn't save today's note" : "Couldn't save your note for \(day)",
                detail: "Open it to try again.", next: .init("Open") { onOpen(page.day, nil) }
            )
            .padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.s)
        }
    }

    private func row(_ note: NoteDay, today: String) -> some View {
        let named = !note.title.isEmpty && note.title != NotePage.Line.LineDate.format(note.day, "EEEE, MMM d")
        let title = note.day == today ? "Today" : note.title
        return NoteDayRow(
            title: named ? note.title : title,
            day: named ? TodayView.headerDate(note.day) : nil,
            firstWords: note.firstWords.isEmpty ? "Nothing written yet" : note.firstWords,
            people: note.faces.compactMap { id in
                friends.all.first { $0.id == id }.map {
                    Bubble.Person(name: $0.name, shortName: $0.name, photo: photos.photo(for: $0.contactId))
                }
            }
        ) { onOpen(note.day, nil) }
    }

    /// The day `count` days before `day`, both YYYY-MM-DD.
    private static func day(daysBefore count: Int, _ day: String) -> String {
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = .gmt
        parse.dateFormat = "yyyy-MM-dd"
        guard let date = parse.date(from: day) else { return day }
        return parse.string(from: date.addingTimeInterval(Double(-count) * 86_400))
    }
}

/// Found lines by day, each day with Open (frame `Friend/tagged-lines`), then the next 50 lines once the end scrolls into
/// view. On Notes for search, and on a friend's lines.
struct FoundDays: View {
    let days: [FoundDay]
    let more: Bool
    let store: NoteLinesStore
    /// The words searched for, in bold where a line has them; empty outside search.
    var matching = ""
    let open: (_ day: String, _ line: String) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: NudgeSpace.s) {
            ForEach(days) { found in
                NoteDayLines(
                    title: NotePage.Line.LineDate.format(found.day, "EEEE, MMM d"),
                    lines: found.lines.map { NoteDayLines.Line(id: $0.id, text: $0.text) },
                    matching: matching.split(whereSeparator: \.isWhitespace).map(String.init)
                ) { open(found.day, $0) }
            }
            if more, store.moreFailed {
                VStack(spacing: NudgeSpace.m) {
                    Text("Couldn't load older lines.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    NudgeButton("Try again", kind: .outlined) { Task { await store.loadMore() } }.fixedSize()
                }
                .frame(maxWidth: .infinity).padding(.top, NudgeSpace.m)
            } else if more {
                ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.m)
                    .task(id: days.last?.day) { await store.loadMore() }
            }
        }
    }
}
