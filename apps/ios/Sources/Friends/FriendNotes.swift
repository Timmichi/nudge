import NudgeUI
import Observation
import SwiftUI
import os

/// Your notes with a line about one friend, newest first, for their page.
@MainActor @Observable final class FriendNotesStore {
    private(set) var notes: [Note] = []
    /// Older ones wait on the server.
    private(set) var more = false
    private(set) var isReading = false
    /// The first read answered, also with a no. Without an answer the page shows no notes: they're all in the Notes tab.
    private(set) var isAnswered = false
    /// "Show more" didn't get through.
    private(set) var problem: String?
    private let api: Client
    private let friendId: String
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client, friendId: String) {
        self.api = api
        self.friendId = friendId
    }

    /// The newest ones again. Older ones read before go, and "Show more" reads them back.
    func load() async {
        if let page = await page(before: nil) {
            (notes, more, problem) = (page.notes, page.more, nil)
        } else {
            await openSaved()
        }
        if !Task.isCancelled { isAnswered = true }
    }

    /// Shows the notes this phone last read, until the server's first answer (specs/020-offline, "Opening").
    func openSaved() async {
        guard !isAnswered, let copy = await SavedCopy.$reading.withValue(true, operation: { await page(before: nil) }),
            !isAnswered
        else { return }
        (notes, more, isAnswered) = (copy.notes, copy.more, true)
    }

    func loadMore() async {
        guard more, !isReading, let last = notes.last else { return }
        isReading = true
        defer { isReading = false }
        guard let page = await page(before: last.id) else {
            problem = "Couldn't get more notes. Try again."
            return
        }
        // The list was read again meanwhile.
        guard notes.last?.id == last.id else { return }
        (notes, more, problem) = (notes + page.notes, page.more, nil)
    }

    private func page(before: String?) async -> (notes: [Note], more: Bool)? {
        do {
            let page = try await api.listNotesByNote(query: .init(friendId: friendId, before: before)).ok.body.json
            return (try page.notes.map { try Note($0) }, page.more)
        } catch {
            guard !Task.isCancelled else { return nil }
            Self.log.error("GET /v1/notes/list failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }
}

/// The newest note about them, then a row that opens the rest under it (spec "A friend's page").
struct FriendNotes: View {
    let notes: FriendNotesStore
    let chips: NoteChips
    let open: (Note) -> Void
    @State private var showsAll = false

    var body: some View {
        if !notes.notes.isEmpty {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("Notes").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
                let days = NoteDays.days(showsAll ? notes.notes : Array(notes.notes.prefix(1)))
                ForEach(days) { day in
                    NoteDayLabel(NoteDays.label(day.id, today: NudgeDay.of(.now)))
                    SettingsGroup {
                        ForEach(day.notes) { note in
                            NoteRow(
                                words: note.lines.map(\.text).joined(separator: "\n"), tags: chips.tags(note.lines),
                                dates: chips.dates(note.lines)
                            ) { open(note) }
                        }
                        if day.id == days.last?.id, let rest { restRow(rest) }
                    }
                }
                if let problem = notes.problem {
                    Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
                }
            }
        }
    }

    /// What the last row says: "All 12 notes", "All notes" while older ones wait on the server, then "Show more".
    private var rest: String? {
        if showsAll { return notes.more ? "Show more" : nil }
        if notes.more { return "All notes" }
        return notes.notes.count > 1 ? "All \(notes.notes.count) notes" : nil
    }

    private func restRow(_ words: String) -> some View {
        SettingsRow(words, isLoading: notes.isReading) {
            if showsAll {
                Task { await notes.loadMore() }
            } else {
                withAnimation(NudgeMotion.settle) { showsAll = true }
            }
        }
    }
}
