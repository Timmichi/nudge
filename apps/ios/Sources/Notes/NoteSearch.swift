import Foundation
import NudgeUI
import Observation
import SwiftUI
import os

/// A line search found, and the note it's on.
struct FoundLine: Equatable, Identifiable {
    let line: NotePage.Line
    let noteId: String
    /// YYYY-MM-DD, the day of its note.
    let day: String
    var id: String { line.id }
}

/// Search on Notes (spec 015, "One running list"): the lines with every word typed, newest day first, 50 at a time in
/// whole days. A new search keeps the last answer until its own comes, so the list never empties while you type.
@MainActor @Observable final class NoteSearch {
    struct Found: Equatable {
        var lines: [FoundLine]
        var more: Bool
    }

    enum State: Equatable {
        case loading
        case loaded(Found)
        case failed
    }

    private(set) var state = State.loading
    /// The last read of older lines failed: the end of the list shows Try again in place of the spinner.
    private(set) var moreFailed = false
    /// The words the lines showing are for.
    private(set) var words = ""
    /// The words last searched for.
    private var asked = ""
    /// Searches started, so an answer for words since changed never shows.
    private var started = 0
    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")
    /// The longest search the server takes.
    private static let longest = 100

    init(api: Client) { self.api = api }

    /// What's typed, as it's searched for.
    static func words(_ typed: String) -> String {
        String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longest))
    }

    func search(_ words: String) async {
        started += 1
        let this = started
        asked = words
        do {
            var found = try await read(words, before: nil)
            guard this == started else { return }
            // The same words again, back from a note: read as far back as showed, so you're where you were, and a line
            // changed or deleted there isn't left behind.
            if words == self.words, case .loaded(let here) = state, let end = here.lines.last?.day {
                while found.more, let last = found.lines.last?.day, last > end {
                    let older = try await read(words, before: last)
                    guard this == started else { return }
                    found = Found(lines: found.lines + older.lines, more: older.more)
                }
            }
            self.words = words
            moreFailed = false
            state = .loaded(found)
        } catch {
            guard !Task.isCancelled, this == started else { return }
            Self.log.error("GET /v1/notes/search failed: \(String(describing: type(of: error)), privacy: .public)")
            // Read again for the same words, what's showing is still their answer.
            if case .loaded = state, self.words == words { return }
            state = .failed
        }
    }

    func tryAgain() async { await search(asked) }

    /// The next lines back, before the last day showing.
    func loadMore() async {
        guard case .loaded(let found) = state, found.more, let last = found.lines.last else { return }
        let this = started
        let words = words
        moreFailed = false
        do {
            let older = try await read(words, before: last.day)
            guard this == started, case .loaded(let now) = state, now == found else {
                // Searched again meanwhile: the end of the list may be the same, so it asks from there itself.
                if words == asked { await loadMore() }
                return
            }
            state = .loaded(Found(lines: now.lines + older.lines, more: older.more))
        } catch {
            // The same words searched again meanwhile change nothing here: the spinner wouldn't ask again by itself.
            guard !Task.isCancelled, words == asked, case .loaded = state else { return }
            Self.log.error(
                "GET /v1/notes/search?before failed: \(String(describing: type(of: error)), privacy: .public)")
            moreFailed = true
        }
    }

    /// Search closed: nothing of it shows when it opens again.
    func clear() {
        started += 1
        words = ""
        asked = ""
        moreFailed = false
        state = .loading
    }

    private func read(_ words: String, before: String?) async throws -> Found {
        let body = try await api.searchNotes(query: .init(q: words, before: before)).ok.body.json
        return Found(
            lines: try body.lines.map { line in
                FoundLine(
                    line: try JSONDecoder().decode(NotePage.Line.self, from: JSONEncoder().encode(line)),
                    noteId: line.noteId, day: line.day)
            }, more: body.more)
    }
}

/// What search found, in the list's place: each line as a row under its day. A tap opens its note.
struct NoteSearchResults: View {
    let search: NoteSearch
    let chips: NoteChips
    let onOpen: (FoundLine) -> Void

    var body: some View {
        switch search.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't search your notes.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await search.tryAgain() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let found) where found.lines.isEmpty:
            Text("No lines with “\(search.words)” in your notes.").font(NudgeFont.text)
                .foregroundStyle(NudgeColor.inkSoft).padding(.top, NudgeSpace.xxl).frame(maxWidth: .infinity)
        case .loaded(let found):
            lines(found)
        }
    }

    private func lines(_ found: NoteSearch.Found) -> some View {
        LazyVStack(alignment: .leading, spacing: NudgeSpace.l) {
            ForEach(NoteDays.days(found.lines, on: \.day)) { day in
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    NoteDayLabel(NoteDays.label(day.id, today: NudgeDay.of(.now)))
                    SettingsGroup {
                        ForEach(day.notes) { found in
                            NoteRow(
                                words: found.line.text, tags: chips.tags([found.line]), dates: chips.dates([found.line])
                            ) {
                                onOpen(found)
                            }
                        }
                    }
                }
            }
            if found.more, search.moreFailed {
                NudgeButton("Try again", kind: .outlined) { Task { await search.loadMore() } }.fixedSize()
                    .frame(maxWidth: .infinity)
            } else if found.more {
                ProgressView().frame(maxWidth: .infinity).task(id: found.lines.last?.id) { await search.loadMore() }
            }
        }
    }
}
