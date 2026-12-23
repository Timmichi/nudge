import Foundation
import NudgeUI
import Observation
import os

/// One note as the server sends it (GET /v1/notes/list, and what reading, saving and restoring one by its id answer).
struct Note: Codable, Equatable, Identifiable {
    let id: String
    /// YYYY-MM-DD, the day it was written.
    let day: String
    var version: String?
    var lines: [NotePage.Line]

    init(id: String, day: String, version: String?, lines: [NotePage.Line]) {
        self.id = id
        self.day = day
        self.version = version
        self.lines = lines
    }

    /// Any of the generated answers for a note, read into this one shape, as `NotePage` is.
    init(_ answer: some Encodable) throws {
        self = try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(answer))
    }

    func isAbout(_ friend: String) -> Bool { lines.contains { line in line.tags.contains { $0.friendId == friend } } }
}

/// Your notes as one running list, newest first (spec 015): everyone's, or only those about the friend whose face is
/// picked. Each list read is kept, so going back to a face shows it at once.
@MainActor @Observable final class NoteListStore {
    struct Notes: Equatable {
        var notes: [Note]
        /// Older ones wait on the server.
        var more: Bool
    }

    enum State: Equatable {
        case loading
        case loaded(Notes)
        case failed
    }

    /// The friend picked, or nil for everyone.
    private(set) var about: String?
    /// The last read of older notes failed: the end of the list shows Try again in place of the spinner.
    private(set) var moreFailed = false

    /// Everyone's list (nil) and each friend's, as last read.
    private var lists: [String?: Notes] = [:]
    /// The lists whose last read failed.
    private var failed: Set<String?> = []
    /// Reads started. One that ends shows only if no later read of the same list has.
    private var reads = 0
    private var shown: [String?: Int] = [:]

    private let api: Client
    private let clock: any Clock<Duration>
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.clock = clock
    }

    /// The list for the face picked. Until a friend's own list is read, it's what everyone's list has about them.
    var state: State {
        if let list = lists[about] { return .loaded(list) }
        if let about, let everyone = lists[nil] {
            let known = Notes(notes: everyone.notes.filter { $0.isAbout(about) }, more: false)
            // Everyone's list is whole, so nothing about them can be missing.
            if !everyone.more { return .loaded(known) }
            // A read that failed ends the list with Try again.
            if !known.notes.isEmpty { return .loaded(Notes(notes: known.notes, more: failed.contains(about))) }
        }
        return failed.contains(about) ? .failed : .loading
    }

    /// The list has been read at least once.
    var isRead: Bool { !lists.isEmpty }

    /// No notes at all, so the tab shows what to write.
    var isFirstTime: Bool { lists[nil] == Notes(notes: [], more: false) }

    // MARK: Reading

    /// A face tapped: a friend's id, or nil for everyone.
    func pick(_ friend: String?) async {
        about = friend
        moreFailed = failed.contains(friend)
        await load()
    }

    /// Reads the newest notes of the list showing. Older ones already read stay, so the list never jumps shorter.
    func load(whole: Bool = false) async {
        let about = about
        reads += 1
        let read = reads
        do {
            let fresh = try await page(about, before: nil)
            guard read > shown[about] ?? 0 else { return }
            shown[about] = read
            failed.remove(about)
            if self.about == about { moreFailed = false }
            lists[about] = whole ? fresh : Self.joined(fresh, lists[about])
        } catch {
            guard !Task.isCancelled, read > shown[about] ?? 0 else { return }
            Self.log.error("GET /v1/notes/list failed: \(String(describing: type(of: error)), privacy: .public)")
            // The end of the list asked for this read, so it offers Try again.
            if whole, self.about == about { moreFailed = true }
            // A list already showing stays as it is.
            guard lists[about] == nil else { return }
            failed.insert(about)
            if self.about == about { moreFailed = true }
        }
    }

    /// The next notes back, after the last one showing.
    func loadMore() async {
        let about = about
        guard let list = lists[about] else { return await load() }
        guard list.more, let last = list.notes.last else { return }
        moreFailed = false
        do {
            let older = try await page(about, before: last.id)
            // The list ends on another note now: its own end reads from there.
            guard var now = lists[about], now.notes.last?.id == last.id else { return }
            now.notes += older.notes
            now.more = older.more
            lists[about] = now
        } catch is Gone {
            // The last note was deleted on another phone, so there's nothing to read from.
            await load(whole: true)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/notes/list?before failed: \(String(describing: type(of: error)), privacy: .public)")
            if self.about == about { moreFailed = true }
        }
    }

    private struct Gone: Error {}

    private func page(_ about: String?, before: String?) async throws -> Notes {
        let answer = try await api.listNotesByNote(query: .init(friendId: about, before: before))
        if before != nil, case .notFound = answer { throw Gone() }
        let body = try answer.ok.body.json
        return Notes(notes: try body.notes.map { try Note($0) }, more: body.more)
    }

    /// The newest notes just read, then the older ones already here.
    private static func joined(_ fresh: Notes, _ here: Notes?) -> Notes {
        guard fresh.more, let here, let last = here.notes.lastIndex(where: { $0.id == fresh.notes.last?.id }) else {
            return fresh
        }
        return Notes(notes: fresh.notes + here.notes[(last + 1)...], more: here.more)
    }
}
