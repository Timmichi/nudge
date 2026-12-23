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
/// picked. The box at the top writes a new one. Each list read is kept, so going back to a face shows it at once.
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
    /// The words in the box. They stay there until they're saved.
    var text = "" {
        // Words cleared after a failed save: what's typed next is a note of its own, never saved over that one.
        didSet { if text.isEmpty { draft = nil } }
    }
    /// The note in the box is on its way.
    private(set) var writing = false
    /// Notes saved from the box: the keyboard goes with each.
    private(set) var saves = 0
    /// What the pill at the top says.
    private(set) var message: Message?
    /// The note just written has words about suicide or self-harm.
    var crisisShown = false

    struct Message: Equatable {
        enum Kind: Equatable {
            /// The note in the box didn't get through. Its words stay there.
            case couldntSave
        }

        let id = UUID()
        let kind: Kind
    }

    /// Everyone's list (nil) and each friend's, as last read.
    private var lists: [String?: Notes] = [:]
    /// The lists whose last read failed.
    private var failed: Set<String?> = []
    /// Reads started. One that ends shows only if nothing newer has: a later read of the same list, or a change here.
    private var reads = 0
    private var shown: [String?: Int] = [:]
    private var lastChange = 0
    /// The note in the box once Save was tapped: its ids stay the same when it's sent again, so it's never saved twice.
    private var draft: Draft?
    private var rereading: Task<Void, Never>?
    private struct Draft {
        let id = UUID().uuidString.lowercased()
        var lineIds: [String] = []
    }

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
            guard read > lastChange, read > shown[about] ?? 0 else { return }
            shown[about] = read
            failed.remove(about)
            if self.about == about { moreFailed = false }
            lists[about] = whole ? fresh : Self.joined(fresh, lists[about])
        } catch {
            guard !Task.isCancelled, read > lastChange, read > shown[about] ?? 0 else { return }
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

    // MARK: Changing

    /// Save on the box, and Try again when it didn't get through.
    func save() async {
        let sent = text
        guard await write(sent) else { return }
        // Anything typed while it was on its way starts the next note.
        if text.hasPrefix(sent) { text = String(text.dropFirst(sent.count)) }
        saves += 1
    }

    /// A new note, written today. With a friend's face picked, it's about them even when their name
    /// isn't in it. Answers whether it was saved.
    func write(_ text: String) async -> Bool {
        let words = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }
        guard !writing, !words.isEmpty else { return false }
        writing = true
        if message?.kind == .couldntSave { message = nil }
        defer { writing = false }
        var draft = draft ?? Draft()
        while draft.lineIds.count < words.count { draft.lineIds.append(UUID().uuidString.lowercased()) }
        self.draft = draft
        do {
            var (note, crisis) = try await save(draft, words)
            if let about { note = try await tagged(note, about) }
            self.draft = nil
            put(note)
            if crisis { crisisShown = true }
            await readIfUnread()
            rereadSoon()
            return true
        } catch {
            Self.log.error("A new note wasn't saved: \(String(describing: type(of: error)), privacy: .public)")
            show(.couldntSave)
            return false
        }
    }

    /// PUT /v1/notes/one/:id. When an earlier try got through and only its answer was lost, the note is there already,
    /// and this one saves over it.
    private func save(_ draft: Draft, _ words: [String]) async throws -> (Note, crisis: Bool) {
        let lines = zip(draft.lineIds, words).map {
            Operations.saveOneNote.Input.Body.jsonPayload.linesPayloadPayload(id: $0, text: $1)
        }
        func put(_ version: String?) async throws -> Operations.saveOneNote.Output {
            try await api.saveOneNote(path: .init(id: draft.id), body: .json(.init(version: version, lines: lines)))
        }
        var answer = try await put(nil)
        if case .conflict(let no) = answer, try no.body.json.error == .changed {
            answer = try await put(try await api.getOneNote(path: .init(id: draft.id)).ok.body.json.version)
        }
        let saved = try answer.ok.body.json
        return (try Note(saved), saved.crisis)
    }

    /// The friend picked, tagged on each line that names nobody; on the first line when all of them name someone.
    private func tagged(_ note: Note, _ friend: String) async throws -> Note {
        var note = note
        let bare = note.lines.filter { $0.tags.isEmpty && $0.unsure.isEmpty }.map(\.id)
        let lines = bare.isEmpty && !note.isAbout(friend) ? note.lines.prefix(1).map(\.id) : bare
        for line in lines {
            let change = NoteLineChange(tags: .init(add: [friend]))
            let answer = try await api.changeNoteLine(path: .init(id: line), body: .json(change.body)).ok.body.json
            note.lines = try NotePage(answer).lines
        }
        return note
    }

    /// Puts a note new here or changed in its place in every list read so far. A note new to a list goes
    /// above the others of its day.
    func put(_ note: Note) {
        lastChange = reads
        for (friend, var list) in lists {
            let at = list.notes.firstIndex { $0.id == note.id }
            if let at { list.notes.remove(at: at) }
            if friend.map(note.isAbout) ?? true, !note.lines.isEmpty {
                let spot = at ?? list.notes.firstIndex { $0.day <= note.day }
                // Older than all that's read: it comes with the rest, further down.
                if let spot { list.notes.insert(note, at: spot) } else if !list.more { list.notes.append(note) }
            }
            lists[friend] = list
        }
    }

    /// Shows a message for as long as other Undos show. Words that couldn't be saved are still in the box.
    private func show(_ kind: Message.Kind) {
        let shown = Message(kind: kind)
        message = shown
        Task { [clock] in
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if self.message == shown { self.message = nil }
        }
    }

    /// A change drops the reads already out. If the list showing was still waiting for its first, it's read again.
    private func readIfUnread() async { if lists[about] == nil { await load() } }

    /// Nudge's own reading of a new note runs within seconds, and in the next minute for later ones: the list is read
    /// again then, so its tags show.
    private func rereadSoon() {
        rereading?.cancel()
        rereading = Task { [clock] in
            for wait in NotePageStore.rereads {
                try? await clock.sleep(for: wait)
                guard !Task.isCancelled else { return }
                await self.load()
            }
        }
    }
}
