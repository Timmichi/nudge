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
}

/// Your notes as one running list, newest first (spec 015).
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

    private(set) var state: State = .loading
    /// The last read of older notes failed: the end of the list shows Try again in place of the spinner.
    private(set) var moreFailed = false
    /// Reads started. One that ends shows only if no later one has.
    private var reads = 0
    private var shown = 0

    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    /// The notes read so far; nil until the first read.
    private var list: Notes? { if case .loaded(let list) = state { list } else { nil } }

    /// No notes at all, so the tab shows what to write.
    var isFirstTime: Bool { list == Notes(notes: [], more: false) }

    // MARK: Reading

    /// Reads the newest notes. Older ones already read stay, so the list never jumps shorter.
    func load(whole: Bool = false) async {
        reads += 1
        let read = reads
        do {
            let fresh = try await page(before: nil)
            guard read > shown else { return }
            shown = read
            moreFailed = false
            state = .loaded(whole ? fresh : Self.joined(fresh, list))
        } catch {
            guard !Task.isCancelled, read > shown else { return }
            Self.log.error("GET /v1/notes/list failed: \(String(describing: type(of: error)), privacy: .public)")
            // The end of the list asked for this read, so it offers Try again.
            if whole { moreFailed = true }
            // A list already showing stays as it is.
            if list == nil { state = .failed }
        }
    }

    /// The next notes back, after the last one showing.
    func loadMore() async {
        guard let list else { return await load() }
        guard list.more, let last = list.notes.last else { return }
        moreFailed = false
        do {
            let older = try await page(before: last.id)
            // The list ends on another note now: its own end reads from there.
            guard var now = self.list, now.notes.last?.id == last.id else { return }
            // One moved by another phone never shows twice.
            let here = Set(now.notes.map(\.id))
            now.notes += older.notes.filter { !here.contains($0.id) }
            now.more = older.more
            state = .loaded(now)
        } catch is Gone {
            // The last note was deleted on another phone, so there's nothing to read from.
            await load(whole: true)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/notes/list?before failed: \(String(describing: type(of: error)), privacy: .public)")
            moreFailed = true
        }
    }

    private struct Gone: Error {}

    private func page(before: String?) async throws -> Notes {
        let answer = try await api.listNotesByNote(query: .init(before: before))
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
