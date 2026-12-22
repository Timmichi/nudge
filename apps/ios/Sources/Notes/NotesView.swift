import NudgeUI
import SwiftUI

/// The Notes tab (spec 015, "What you can do" 1; frame `Notes/list`): today first, made on its first save, then your
/// days with a note, This week and then Earlier. Tapping one opens its page.
struct NotesView: View {
    let store: NotesStore
    let friends: FriendsStore
    let photos: ContactPhotos
    let onOpen: (String) -> Void
    /// Notes is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown

    var body: some View {
        ListPage(tab: .notes, pinned: { unsaved }) {
            content
        }
        .refreshable { await store.load() }
        // Read again each time the tab shows: a note saved from the chat or another phone shows up.
        .onChange(of: shown) { _, shown in if shown { Task { await store.load() } } }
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
                detail: "Open it to try again.", next: .init("Open") { onOpen(page.day) }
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
        ) { onOpen(note.day) }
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
