import Foundation
import NudgeUI
import Observation
import os

/// One note on its own screen, as you type it (spec 015, "One running list"; plan.md "Saving and tagging"): it opens
/// with the words the list has, reads them again from GET /v1/notes/one/:id, saves with PUT a moment after typing stops,
/// and is read again a few seconds later so Nudge's tags show.
@MainActor @Observable final class NotePageStore {
    /// A line as typed: the server's id, or a new one the app made.
    struct Typed: Equatable, Identifiable {
        let id: String
        var text: String

        init(id: String = UUID().uuidString.lowercased(), text: String = "") {
            self.id = id
            self.text = text
        }

        init(_ line: NotePage.Line) { self.init(id: line.id, text: line.text) }

        var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Why what's typed isn't saved.
    enum Problem: Equatable {
        case couldntSave
        /// A change from a line's menu didn't get through: Try again sends it again.
        case couldntChange([LineChange])
        case full
        case inRecentlyDeleted
        /// Delete note didn't get through: the page stays, and Try again sends it again.
        case couldntDelete
    }

    /// A change from the note's menus, and the line it's for.
    struct LineChange: Equatable {
        let line: String
        let change: NoteLineChange
    }

    let id: String
    let day: String
    /// The server's latest answer: each line's tags and dates by id, and the version the next save starts from.
    private(set) var page: NotePage
    /// The lines as typed, ending with an empty one where new words go.
    private(set) var lines: [Typed]
    private(set) var problem: Problem?
    /// The last Split into lines, while its Undo shows.
    private(set) var split: Split?

    /// A line split into lines: the line as it was, and the ids of the lines it became (the first keeps its id).
    struct Split: Equatable {
        let id = UUID()
        let was: Typed
        let pieces: [String]
    }
    /// A save answered that a new or changed line has words about suicide or self-harm: the crisis screen shows once
    /// for a line, not again at each pause while it's typed.
    var crisisShown = false
    /// The lines the crisis screen showed for.
    private var crisisLines: Set<String> = []
    /// Lines sent in a save whose answer was lost, so nothing said yet whether they need the crisis screen.
    private var unheard: Set<String> = []
    /// A pasted line came back from the server in pieces: the keyboard goes from the line to its last piece.
    private(set) var moved: Moved?

    struct Moved: Equatable {
        let from: String
        let to: String
    }

    /// The most lines the server takes in one note (PUT /v1/notes/one/:id).
    static let mostLines = 1000
    /// How long after the last keystroke the page saves.
    static let pause: Duration = .seconds(1)
    /// When to read the page again after a save: Nudge's reading call runs within seconds of the first save in a minute
    /// and in the next minute for later ones (READ_LINES_JOB).
    static let rereads: [Duration] = [.seconds(5), .seconds(60)]

    private let api: Client
    private let clock: any Clock<Duration>
    /// Typed since the last save was sent.
    private var edited = false
    private var saving: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
    /// Saves and menu changes sent, so a read that started before one never lands over its answer.
    private var sends = 0
    private var rereading: Task<Void, Never>?
    /// Restore is out.
    private var restoring = false
    /// Delete note went through: the page is in Recently deleted, and leaving it saves nothing.
    private(set) var deleted = false
    /// Delete note is out.
    private(set) var deleting = false
    /// Every line id the server has sent, so a line saved elsewhere is told apart from one deleted here.
    private var seen: Set<String> = []
    /// The menu change out, so the next one waits for its answer and the page never shows older tags over newer.
    private var changing: Task<Void, Never>?
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client, note: Note, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.clock = clock
        id = note.id
        day = note.day
        page = NotePage(note)
        lines = note.lines.map { Typed($0) } + [Typed()]
        seen = Set(note.lines.map(\.id))
    }

    /// Every word was cleared. It's never saved like that: its last words stay on the server, and leaving it deletes it
    /// with Undo (`NoteListStore.left`).
    var emptied: Bool { !page.lines.isEmpty && lines.allSatisfy(\.isBlank) }

    /// Words typed here that the server doesn't have yet.
    var unsent: Bool { edited && !emptied }

    /// The note as it stands here, with the words typed since the last save: what the list shows once it's left. An
    /// emptied one has its last words.
    var note: Note {
        Note(
            id: id, day: day, version: page.version,
            lines: emptied
                ? page.lines
                : lines.filter { !$0.isBlank }.map { typed in
                    var line = saved(typed.id)
                    line.text = typed.text
                    return line
                })
    }

    /// A line as the server last sent it; one not saved yet has no tags or dates.
    func saved(_ line: String) -> NotePage.Line {
        page.lines.first { $0.id == line }
            ?? NotePage.Line(id: line, text: "", writtenOn: day, tags: [], unsure: [], me: nil, dates: [])
    }

    /// The note as the server has it; what's here stays when it can't be read. While something typed is unsaved, the save
    /// coming up reads it again instead. A new note isn't there yet.
    func load() async {
        guard page.version != nil, !edited, saving == nil else { return }
        let before = sends
        do {
            let read = try await read()
            guard !edited, saving == nil, sends == before else { return }
            adopt(read, words: true)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error(
                "GET /v1/notes/one/:id failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
        }
    }

    /// Words typed into a line. A line break ends the line: what follows it goes on new lines below. Answers the id of
    /// the line that should take the keyboard, or nil when it stays.
    @discardableResult func type(_ text: String, into id: String) -> String? {
        guard let at = lines.firstIndex(where: { $0.id == id }), lines[at].text != text else { return nil }
        // Typing into a piece ends the split's Undo, which would throw the new words away.
        if split?.pieces.contains(id) == true { split = nil }
        let pieces = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        lines[at].text = pieces[0]
        var added = pieces.dropFirst().map { Typed(text: $0) }
        var next = added.last?.id
        // Return at the end of the line above the empty last one moves down to it instead of adding another.
        if added.last?.text == "", at + 1 < lines.count, lines[at + 1].text.isEmpty {
            added.removeLast()
            next = added.last?.id ?? lines[at + 1].id
        }
        lines.insert(contentsOf: added, at: at + 1)
        if lines.last?.text.isEmpty != true { lines.append(Typed()) }
        changed()
        return next
    }

    /// The keyboard left a line: an emptied one goes, apart from the last, where new words go.
    func leave(_ id: String) {
        guard let at = lines.firstIndex(where: { $0.id == id }), at < lines.count - 1, lines[at].isBlank else { return }
        lines.remove(at: at)
    }

    /// A change from the note's menus, on each line it's for (PATCH /v1/notes/lines/:id), once what's typed is saved, so
    /// a new line is on the server first. The answer is the note with its tags and dates as they are now; its version
    /// doesn't move. When one doesn't get through, it and those after it wait for Try again.
    func change(_ changes: [LineChange]) async {
        let before = changing
        let task = Task {
            await before?.value
            await send(changes)
        }
        changing = task
        await task.value
    }

    /// Try again on "Couldn't save": the menu change that didn't get through, or the page.
    func tryAgain() async {
        if case .couldntChange(let changes) = problem {
            // The toast goes while it's out, so a second tap doesn't send it twice.
            problem = nil
            await change(changes)
        } else {
            await save()
        }
    }

    /// Leaving the page: what's typed is saved, after any menu change still out, so a change that fails stays on the
    /// list.
    func finish() async {
        // A delete that didn't get through is said on the page only: the list has nothing to try again.
        if problem == .couldntDelete { problem = nil }
        await changing?.value
        await flush()
    }

    /// Split into lines (spec 015, item 8): the line cut at its sentence ends by code, the first piece keeping its id,
    /// saved at once so each piece is read on its own. "Split into 5 lines · Undo" shows for 6 s.
    func splitLine(_ id: String) async {
        guard let at = lines.firstIndex(where: { $0.id == id }) else { return }
        let pieces = Self.sentences(lines[at].text)
        guard pieces.count > 1 else { return }
        let typed = [Typed(id: id, text: pieces[0])] + pieces.dropFirst().map { Typed(text: $0) }
        let shown = Split(was: lines[at], pieces: typed.map(\.id))
        // Crisis words in the line showed the crisis screen once already: its pieces don't show it again.
        if crisisLines.contains(id) { crisisLines.formUnion(typed.map(\.id)) }
        lines.replaceSubrange(at...at, with: typed)
        split = shown
        edited = true
        Task { [clock] in
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if self.split == shown { self.split = nil }
        }
        await flush()
        // Not saved: the toast says so in place of Undo. A menu change that failed earlier isn't this save's.
        if problem != nil, !changeFailed, split == shown { split = nil }
    }

    /// Undo on the split: the line back as it was, the pieces after its first gone.
    func undoSplit() async {
        guard let split else { return }
        self.split = nil
        guard let at = lines.firstIndex(where: { $0.id == split.was.id }) else { return }
        lines.removeAll { split.pieces.dropFirst().contains($0.id) }
        lines[at] = split.was
        edited = true
        await flush()
    }

    /// A line's sentences: cut after ".", "!" or "?" followed by a space, as the server cuts a long paste.
    static func sentences(_ text: String) -> [String] {
        var pieces: [String] = []
        var current = ""
        for char in text {
            if char.isWhitespace, let last = current.last, ".!?".contains(last) {
                pieces.append(current)
                current = ""
            } else if !(char.isWhitespace && current.isEmpty && !pieces.isEmpty) {
                current.append(char)
            }
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    /// Saves now what's waiting for the pause: leaving the page, or before changing a line on the server.
    func flush() async {
        waiting?.cancel()
        await save()
    }

    /// Saves the page as typed, after any save still out.
    func save() async {
        while let out = saving { await out.value }
        guard edited, !deleted else { return }
        // The task clears `saving` itself, so whichever waiter wakes first sees the save as done.
        let task = Task {
            await send(tries: 2)
            saving = nil
        }
        saving = task
        await task.value
    }

    /// Delete note (spec 015, item 9): what's typed is saved first, so it waits in Recently deleted with the rest, then
    /// the page goes there for 30 days. Answers whether it did; words that couldn't be saved stop it. An emptied one goes
    /// with its last words.
    func delete() async -> Bool {
        deleting = true
        defer { deleting = false }
        await finish()
        // Words that couldn't be saved would be lost for good: the page keeps them, with its Try again. A note already in
        // Recently deleted goes, as it was when it got there.
        guard !edited || emptied || problem == .inRecentlyDeleted else { return false }
        rereading?.cancel()
        do {
            guard case .noContent = try await api.deleteOneNote(path: .init(id: id)) else { throw Refused() }
            deleted = true
            edited = false
            waiting?.cancel()
            problem = nil
            return true
        } catch {
            Self.log.error(
                "DELETE /v1/notes/one/:id failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
            problem = .couldntDelete
            return false
        }
    }

    private struct Refused: Error {}

    /// Restore on "This note is in Recently deleted": its lines come back, with what was typed since.
    func restore() async {
        // A second tap while the first is out would merge and save what was typed twice.
        guard problem == .inRecentlyDeleted, !restoring else { return }
        restoring = true
        defer { restoring = false }
        do {
            let restored = try NotePage(await api.restoreOneNote(path: .init(id: id)).ok.body.json)
            problem = nil
            // Lines shown here before the page was deleted elsewhere come back, rather than read as deleted here. A
            // line in the last page read here and gone from this one was deleted here, and stays gone.
            seen.subtract(Set(restored.lines.map(\.id)).subtracting(page.lines.map(\.id)))
            catchUp(restored)
            await save()
        } catch {
            Self.log.error(
                "POST /v1/notes/one/:id/restore failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
            problem = .couldntSave
        }
    }

    // MARK: Saving

    private func send(_ changes: [LineChange]) async {
        // A change on a piece ends the split's Undo, which would delete the piece with its change.
        if let split, changes.contains(where: { split.pieces.contains($0.line) }) { self.split = nil }
        await flush()
        // A read out now would land with the tags from before this change.
        sends += 1
        var left = changes
        do {
            while let next = left.first {
                let answer = try await api.changeNoteLine(path: .init(id: next.line), body: .json(next.change.body))
                adopt(try NotePage(answer.ok.body.json), words: !edited && saving == nil)
                left.removeFirst()
            }
            // Only this change's own toast goes: a typing save that failed still says so.
            if changeFailed { problem = nil }
        } catch {
            Self.log.error(
                "PATCH /v1/notes/lines/:id failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
            // A full page or one in Recently deleted keeps its own toast, with Restore.
            if problem != .full, problem != .inRecentlyDeleted { problem = .couldntChange(left) }
        }
    }

    /// A menu change didn't get through, and waits for Try again.
    var changeFailed: Bool {
        if case .couldntChange = problem { true } else { false }
    }

    private func changed() {
        edited = true
        rereading?.cancel()
        waiting?.cancel()
        waiting = Task { [clock] in
            try? await clock.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            await self.save()
        }
    }

    private func send(tries: Int) async {
        let sent = lines.filter { !$0.isBlank }
        guard !sent.isEmpty else {
            // What couldn't be saved is gone too, so there's nothing to try again.
            if problem == .couldntSave || problem == .full { problem = nil }
            edited = true
            return
        }
        guard sent.count <= Self.mostLines else {
            problem = .full
            edited = true
            return
        }
        edited = false
        sends += 1
        let new = Set(sent.filter { line in page.lines.first { $0.id == line.id }?.text != line.text }.map(\.id))
        // Deleted here before this save's answer comes, they aren't words from another phone.
        seen.formUnion(new)
        let body = Operations.saveOneNote.Input.Body.jsonPayload(
            version: page.version, lines: sent.map { .init(id: $0.id, text: $0.text) })
        do {
            switch try await api.saveOneNote(path: .init(id: id), body: .json(body)) {
            case .ok(let ok):
                let answer = try ok.body.json
                adopt(try NotePage(answer), words: !edited)
                // A menu change that didn't get through keeps its toast and Try again.
                if !changeFailed { problem = nil }
                unheard = []
                if answer.crisis { sayCrisis(new) }
                rereadSoon()
                return
            case .conflict(let no):
                switch try? no.body.json.error {
                case .changed where tries > 1:
                    catchUp(try await heard(try await read()))
                    await send(tries: tries - 1)
                    return
                case .note_full: problem = .full
                case .in_recently_deleted: problem = .inRecentlyDeleted
                default: problem = .couldntSave
                }
            default: problem = .couldntSave
            }
        } catch {
            Self.log.error(
                "PUT /v1/notes/one/:id failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
            unheard.formUnion(new)
            problem = .couldntSave
        }
        // Not saved: the words wait for Try again or the next keystroke.
        edited = true
    }

    private func sayCrisis(_ lines: Set<String>) {
        if !lines.isSubset(of: crisisLines) { crisisShown = true }
        crisisLines.formUnion(lines)
    }

    /// The note was changed on the server, maybe by a save from here whose answer was lost: its own words are sent back
    /// as they are, which changes nothing and says whether they need the crisis screen.
    private func heard(_ there: NotePage) async throws -> NotePage {
        let lost = unheard.intersection(there.lines.map(\.id))
        guard !lost.isEmpty else { return there }
        let body = Operations.saveOneNote.Input.Body.jsonPayload(
            version: there.version, lines: there.lines.map { .init(id: $0.id, text: $0.text) })
        let answer = try await api.saveOneNote(path: .init(id: id), body: .json(body)).ok.body.json
        unheard = []
        if answer.crisis { sayCrisis(lost) }
        return try NotePage(answer)
    }

    /// The server's answer, and its words when nothing was typed since and they differ from what's here (a pasted
    /// line over 2,000 characters comes back in pieces, or another phone changed the page). Empty lines being typed
    /// into are never sent, so the server's words alone would drop them.
    private func adopt(_ read: NotePage, words: Bool) {
        page = read
        seen.formUnion(read.lines.map(\.id))
        let theirs = read.lines.map { Typed($0) }
        guard words, theirs != lines.filter({ !$0.isBlank }) else { return }
        // Words saved elsewhere into a piece end the split's Undo, which would put the old line back over them.
        if let split,
            theirs.contains(where: { line in
                split.pieces.contains(line.id) && lines.first { $0.id == line.id }.map { $0.text != line.text } == true
            })
        {
            self.split = nil
        }
        moved = Self.lastPiece(of: lines, in: theirs)
        lines = theirs + [lines.last.flatMap { $0.text.isEmpty ? $0 : nil } ?? Typed()]
    }

    /// A line here whose words came back cut short, followed by lines new to this phone: the pieces of a long paste.
    private static func lastPiece(of here: [Typed], in theirs: [Typed]) -> Moved? {
        let ids = Set(here.map(\.id))
        for (at, line) in theirs.enumerated() {
            guard let typed = here.first(where: { $0.id == line.id }), typed.text.count > line.text.count,
                typed.text.hasPrefix(line.text)
            else { continue }
            let pieces = theirs[(at + 1)...].prefix { !ids.contains($0.id) }
            if let last = pieces.last { return Moved(from: line.id, to: last.id) }
        }
        return nil
    }

    /// Another phone, or the chat, saved this page since it was read here. A line typed into here keeps its words;
    /// any other line takes the words saved there, or goes if it was deleted there. Lines saved there that this phone
    /// never had join after the line they follow there, so the next save keeps both.
    private func catchUp(_ read: NotePage) {
        lines = Self.sameWords(read, lines) ? read.lines.map { Typed($0) } + [Typed()] : merged(read)
        page = read
        seen.formUnion(read.lines.map(\.id))
        edited = true
    }

    /// Every word is there already, from a save whose answer was lost: only the server's cuts in a long line differ.
    private static func sameWords(_ there: NotePage, _ here: [Typed]) -> Bool {
        let words = { (lines: [String]) in lines.joined().filter { !$0.isWhitespace } }
        return words(there.lines.map(\.text)) == words(here.map(\.text))
    }

    private func merged(_ read: NotePage) -> [Typed] {
        let before = Dictionary(uniqueKeysWithValues: page.lines.map { ($0.id, $0.text) })
        let theirs = Dictionary(uniqueKeysWithValues: read.lines.map { ($0.id, $0.text) })
        var merged = lines.compactMap { line -> Typed? in
            guard before[line.id] == line.text else { return line }
            return theirs[line.id].map { Typed(id: line.id, text: $0) }
        }
        let here = Set(lines.map(\.id))
        for (at, line) in read.lines.enumerated() where !seen.contains(line.id) && !here.contains(line.id) {
            let follows = read.lines[..<at].last { earlier in merged.contains { $0.id == earlier.id } }
            let spot = follows.flatMap { earlier in merged.firstIndex { $0.id == earlier.id } }.map { $0 + 1 } ?? 0
            merged.insert(Typed(line), at: spot)
        }
        if merged.last?.text.isEmpty != true { merged.append(Typed()) }
        return merged
    }

    private func rereadSoon() {
        rereading?.cancel()
        rereading = Task { [clock] in
            for wait in Self.rereads {
                try? await clock.sleep(for: wait)
                guard !Task.isCancelled else { return }
                await self.load()
            }
        }
    }

    private func read() async throws -> NotePage {
        try NotePage(await api.getOneNote(path: .init(id: id)).ok.body.json)
    }
}

extension NotePageStore: Hashable {
    nonisolated static func == (a: NotePageStore, b: NotePageStore) -> Bool { a === b }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
