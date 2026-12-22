import Foundation
import Observation
import os

/// A line found in your notes, with its day: from search, or tagged to a friend.
struct FoundLine: Equatable, Identifiable {
    let id: String
    let text: String
    /// The day's page it's on, YYYY-MM-DD.
    let day: String
}

/// One day's lines in a list of found lines, in their order on the page.
struct FoundDay: Equatable, Identifiable {
    let day: String
    let lines: [FoundLine]
    var id: String { day }
}

/// Lines found in your notes, newest day first, 50 at a time in whole days (spec 015, decision 20): a search of all
/// notes (GET /v1/notes/search), or a friend's lines (GET /v1/friends/:id/notes). A new search keeps the last answer
/// showing until its own arrives, so the list never empties and jumps back while you type.
@MainActor @Observable final class NoteLinesStore {
    enum State: Equatable {
        case loading
        case loaded([FoundDay], more: Bool)
        case failed
    }

    /// One page of lines, and whether older ones are left.
    struct Page {
        let lines: [FoundLine]
        let more: Bool
    }

    /// Reads one page: the newest, or the one before a day.
    typealias Read = (_ before: String?) async throws -> Page

    private(set) var state = State.loading
    /// The last read of older days failed: the end of the list shows Try again in place of the spinner.
    private(set) var moreFailed = false
    private var read: Read
    /// Reads started, so an answer for words since changed never replaces the newer one.
    private var started = 0
    private let what: String
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// - Parameter what: the route, for the log ("GET /v1/notes/search"); never the words searched.
    init(_ what: String, read: @escaping Read) {
        self.what = what
        self.read = read
    }

    /// Reads the newest page again. If that fails, what's showing stays: it's still the answer for these words.
    func load() async { await show(read, again: true) }

    /// Reads again only when something shows, as after coming back from a page that may have changed: nothing is read
    /// for search that was closed, or that's still waiting on its first answer.
    func reloadShown() async {
        guard case .loaded = state else { return }
        await load()
    }

    /// Reads with new words: what's showing stays until the answer comes.
    func show(_ read: @escaping Read) async { await show(read, again: false) }

    private func show(_ read: @escaping Read, again: Bool) async {
        self.read = read
        started += 1
        let this = started
        do {
            let page = try await read(nil)
            guard this == started else { return }
            moreFailed = false
            state = .loaded(Self.byDay(page.lines), more: page.more)
        } catch {
            guard !Task.isCancelled, this == started else { return }
            Self.log.error(
                "\(self.what, privacy: .public) failed: \(String(describing: type(of: error)), privacy: .public)")
            if again, case .loaded = state { return }
            state = .failed
        }
    }

    /// Search closed: nothing shows from the last words when it opens again.
    func clear() {
        started += 1
        moreFailed = false
        state = .loading
    }

    /// The next 50 lines back, before the last day showing.
    func loadMore() async {
        guard case .loaded(let days, more: true) = state, let last = days.last else { return }
        let this = started
        moreFailed = false
        do {
            let page = try await read(last.day)
            guard this == started, case .loaded(let now, _) = state, now.last == last else { return }
            state = .loaded(Self.byDay(now.flatMap(\.lines) + page.lines), more: page.more)
        } catch {
            guard !Task.isCancelled, this == started else { return }
            Self.log.error(
                "\(self.what, privacy: .public)?before failed: \(String(describing: type(of: error)), privacy: .public)"
            )
            moreFailed = true
        }
    }

    /// Lines in the server's order (newest day first, each day's in page order), one group a day.
    static func byDay(_ lines: [FoundLine]) -> [FoundDay] {
        var days: [FoundDay] = []
        for line in lines {
            if days.last?.day == line.day {
                days[days.count - 1] = FoundDay(day: line.day, lines: days[days.count - 1].lines + [line])
            } else {
                days.append(FoundDay(day: line.day, lines: [line]))
            }
        }
        return days
    }
}

extension NoteLinesStore {
    /// Search all notes, or one friend's, for every word typed.
    static func search(_ api: Client, words: String, friendId: String? = nil) -> Read {
        { before in
            let body = try await api.searchNotes(query: .init(q: words, friendId: friendId, before: before)).ok.body
                .json
            return Page(lines: body.lines.map { FoundLine(id: $0.id, text: $0.text, day: $0.day) }, more: body.more)
        }
    }

    /// The lines tagged to a friend.
    static func friend(_ api: Client, id: String) -> Read {
        { before in
            let body = try await api.getFriendNotes(path: .init(id: id), query: .init(before: before)).ok.body.json
            return Page(lines: body.lines.map { FoundLine(id: $0.id, text: $0.text, day: $0.day) }, more: body.more)
        }
    }
}
