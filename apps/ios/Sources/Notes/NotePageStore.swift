import Foundation
import NudgeUI
import Observation
import os

/// One note on its own page, as you type it (spec 015, "One running list"; plan.md "Saving and tagging"): a new one opens
/// empty, and one from the list with the words the list has, read again from GET /v1/notes/one/:id. It saves with PUT a
/// moment after typing stops, and is read again a few seconds later so Nudge's tags show.
@MainActor @Observable final class NotePageStore {
    /// A line as typed: the server's id, or a new one the app made. An empty one is only shown, never sent.
    struct Typed: Codable, Equatable, Identifiable {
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
    /// Opened as a blank page, and not left since: it has the keyboard, and no menu to delete it with yet.
    var isNew: Bool
    /// The server's latest answer: each line's tags and dates by id, and the version the next save starts from.
    private(set) var page: NotePage
    /// The lines as typed: at least one, with any empty ones between them.
    private(set) var lines: [Typed]
    private(set) var problem: Problem?
    /// Words here aren't on the server yet: typed since the last save, or sent in one that hasn't answered.
    private(set) var unsent = false
    /// The day each line not saved yet was typed, by its id.
    private var writtenOn: [String: String] = [:]
    /// A save from this page got through, so the page says when its words are saved.
    private var savedHere = false
    /// The last Split into lines, while its Undo shows.
    private(set) var split: Split?

    /// A line split into lines: the line as it was, and the lines in its place.
    struct Split: Equatable {
        let id = UUID()
        let was: Typed
        /// The ids of the lines now in its place, the first its own.
        let lines: [String]
        /// How many it became, for the words over Undo.
        let count: Int
    }
    /// A save answered that a new or changed line has words about suicide or self-harm: the crisis screen shows once
    /// for a line, not again at each pause while it's typed.
    var crisisShown = false
    /// The lines the crisis screen showed for.
    private var crisisLines: Set<String> = []
    /// Lines sent in a save whose answer was lost, so nothing said yet whether they need the crisis screen.
    private var unheard: Set<String> = []

    /// The most lines the server takes in one note (PUT /v1/notes/one/:id).
    static let mostLines = 1000
    /// How long after the last keystroke the page saves.
    static let pause: Duration = .seconds(1)
    /// When to read the page again after a save: Nudge's reading call runs within seconds of the first save in a minute
    /// and in the next minute for later ones (READ_LINES_JOB).
    static let rereads: [Duration] = [.seconds(5), .seconds(60)]

    /// The list is read again too: closed from here and opened with no connection, Nudge shows its saved copy.
    var onReread: () async -> Void = {}
    /// Try again sends what the words wait for first: an Undo of this note's delete.
    var beforeTryAgain: () async -> Void = {}
    private let api: Client
    private let clock: any Clock<Duration>
    /// Where the words wait on this phone until they're saved.
    private let kept: KeptNotes?
    /// Your friends, for the names in words not saved yet.
    private let friends: () -> [FriendItem]
    /// Typed since the last save was sent.
    private var edited = false
    /// The last save got no answer, so the words go when there's a connection.
    private var cutOff = false
    private var saving: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
    /// Saves and menu changes sent, so a read that started before one never lands over its answer.
    private var sends = 0
    private var rereading: Task<Void, Never>?
    /// Restore is out.
    private var restoring = false
    /// Delete note went through, or waits for a connection: leaving the page saves nothing.
    private(set) var deleted = false
    /// Undo took the delete back before it was sent.
    private(set) var takenBack = false
    /// Delete note is out.
    private(set) var deleting = false
    /// Every line id the server has sent, so a line saved elsewhere is told apart from one deleted here.
    private var seen: Set<String> = []
    /// The menu change out, so the next one waits for its answer and the page never shows older tags over newer.
    private var changing: Task<Void, Never>?
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// - Parameters:
    ///   - note: as the list has it, or one with no lines for a new note. Words of it still waiting in `kept` come back.
    ///   - isNew: opened as a blank page.
    init(
        api: Client, note: Note, isNew: Bool = false, kept: KeptNotes? = nil,
        friends: @escaping () -> [FriendItem] = { [] }, clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.api = api
        self.clock = clock
        self.kept = kept
        self.friends = friends
        self.isNew = isNew
        id = note.id
        if let typed = kept?.all[note.id] {
            page = NotePage(typed.note)
            lines = typed.lines
            unheard = typed.unheard
            seen = typed.unheard
            crisisLines = typed.crisisLines
            writtenOn = typed.writtenOn ?? [:]
            edited = true
            unsent = true
        } else {
            page = NotePage(note)
            lines = NoteText.shown(note.lines.map { Typed($0) })
        }
        seen.formUnion(page.lines.map(\.id))
    }

    /// The day it was written.
    var day: String { page.day }

    /// The whole note as one text, a row for each line.
    var text: String { lines.map(\.text).joined(separator: "\n") }

    var hasWords: Bool { !lines.allSatisfy(\.isBlank) && !onlyStarted }

    /// What a new note opens with that isn't yours yet: the friend's name, from their page, or an example's words, which
    /// say made-up things about a real friend. Alone it's never saved, and leaving it leaves nothing.
    var starter: String?

    private var onlyStarted: Bool {
        guard let starter, !isThere else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            == starter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every word was cleared. It's never saved like that: its last words stay on the server, and leaving it deletes it
    /// with Undo (`NoteListStore.left`).
    var emptied: Bool { !page.lines.isEmpty && !hasWords }

    /// Some of it is on the server, or may be: a save's answer hasn't come.
    var isThere: Bool { page.version != nil || !unheard.isEmpty }

    /// "Saved" by the day: words typed here are on the server, all of them.
    var isSaved: Bool { savedHere && !unsent && hasWords && problem == nil }

    /// The lines with words, as typed: each with the server's tags and dates while its words are the same, or the ones
    /// found in it on the phone.
    var typedLines: [NotePage.Line] {
        let friends = friends()
        return lines.filter { !$0.isBlank }.map { saved($0.id).typed($0.text, friends: friends) }
    }

    /// The note as it stands here, with the words typed since the last save: what the list shows once it's left. An
    /// emptied one has its last words.
    var note: Note { Note(id: id, day: day, version: page.version, lines: emptied ? page.lines : typedLines) }

    /// A line as the server last sent it; one not saved yet has no words, tags or dates, and the day it was typed.
    func saved(_ line: String) -> NotePage.Line {
        page.lines.first { $0.id == line }
            ?? NotePage.Line(
                id: line, text: "", writtenOn: writtenOn[line] ?? NudgeDay.of(.now), tags: [], unsure: [], me: nil,
                dates: [])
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

    /// The whole text as typed. Only words are saved: an empty line on its own changes nothing on the server.
    func type(_ text: String) {
        guard text != self.text else { return }
        let words = lines.filter { !$0.isBlank }
        lines = NoteText.lines(text, from: lines)
        guard lines.filter({ !$0.isBlank }) != words else { return }
        // Typing ends the split's Undo, which could throw the new words away.
        split = nil
        changed()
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
            await beforeTryAgain()
            await change(changes)
        } else {
            await beforeTryAgain()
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
        let typed = NoteText.shown(
            pieces.enumerated().map { at, words in at == 0 ? Typed(id: id, text: words) : Typed(text: words) })
        let shown = Split(was: lines[at], lines: typed.map(\.id), count: pieces.count)
        // Crisis words in the line showed the crisis screen once already: its pieces don't show it again.
        if crisisLines.contains(id) { crisisLines.formUnion(typed.map(\.id)) }
        lines.replaceSubrange(at...at, with: typed)
        split = shown
        edited = true
        unsent = true
        keep()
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
        lines[at] = split.was
        lines.removeAll { split.lines.dropFirst().contains($0.id) }
        edited = true
        unsent = true
        keep()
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

    /// Saves until everything typed is on the server, also what's typed meanwhile. Answers whether it is.
    func saveAll() async -> Bool {
        repeat { await flush() } while unsent && hasWords && (problem == nil || changeFailed)
        return !unsent
    }

    /// Saves the page as typed, after any save still out.
    func save() async {
        while let out = saving { await out.value }
        guard edited, !deleted else { return }
        // Undo of its delete still waits, so to the server it's in Recently deleted: the words go after that.
        guard kept?.deleted[id]?.undone != true else {
            cutOff = true
            problem = .couldntSave
            return
        }
        // The task clears `saving` itself, so whichever waiter wakes first sees the save as done.
        let task = Task {
            await send(tries: 2)
            saving = nil
        }
        saving = task
        await task.value
    }

    /// Delete note (spec 015, item 9): what's typed is saved first, so it waits in Recently deleted with the rest, then
    /// the page goes there for 30 days. With no connection both wait on this phone (specs/020-offline, "Saving"). Answers
    /// whether it's gone from the list; words the server won't take stop it. An emptied one goes with its last words.
    func delete() async -> Bool {
        let neverLeft = kept?.deleted[id]?.neverLeft ?? true
        // Deleted again after Undo, with the first delete or its restore still out: the list sees to it once that's
        // answered.
        if kept?.deletesOut.contains(id) == true {
            keepDeleted(neverLeft: neverLeft)
            return waits(neverLeft: neverLeft)
        }
        deleting = true
        kept?.deletesOut.insert(id)
        defer {
            deleting = false
            kept?.deletesOut.remove(id)
        }
        // Kept before it's sent, so closing Nudge now doesn't lose it.
        keepDeleted(neverLeft: neverLeft)
        await finish()
        // Undo took it back meanwhile, or whoever was signed in left.
        guard kept?.isGone(id) != false else {
            takenBack = true
            return false
        }
        // Words that couldn't be saved would be lost for good: the page keeps them, with its Try again. A note already in
        // Recently deleted goes, as it was when it got there.
        guard !unsent || !hasWords || problem == .inRecentlyDeleted else {
            if cutOff, kept != nil { return waits(neverLeft: neverLeft) }
            kept?.keepDeleted(nil, id: id)
            return false
        }
        rereading?.cancel()
        // From here the server may have it, whatever happens to the answer.
        keepDeleted(neverLeft: false)
        do {
            switch try await api.deleteOneNote(path: .init(id: id)) {
            // Not there: deleted for good somewhere else, so it's gone all the same.
            case .noContent, .notFound: break
            case .unauthorized: throw Refused(answer: .refused("unauthorized"))
            case .undocumented(let status, _): throw Refused(answer: Saving.undocumented(status))
            }
            // Undone meanwhile, it stays until it's restored.
            if kept?.isGone(id) == true { kept?.keepDeleted(nil, id: id) }
            deleted = true
            edited = false
            // Words kept here that aren't this page's were typed after Undo, on the page opened since: they stay.
            if unsent {
                unsent = false
                keep()
            }
            waiting?.cancel()
            problem = nil
            return true
        } catch {
            Self.log.error(
                "DELETE /v1/notes/one/:id failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
            let answer = (error as? Refused)?.answer ?? Saving.thrown(error)
            if case .failed(let unsent) = answer, kept != nil { return waits(neverLeft: neverLeft && unsent) }
            takenBack = kept?.isGone(id) == false
            kept?.keepDeleted(nil, id: id)
            problem = .couldntDelete
            return false
        }
    }

    private struct Refused: Error { let answer: Saving.Answer<Saving.Saved> }

    /// The delete waits on this phone for a connection, unless Undo took it back.
    private func waits(neverLeft: Bool) -> Bool {
        guard kept?.isGone(id) == true else {
            if neverLeft { kept?.keepDeleted(nil, id: id) }
            takenBack = true
            return false
        }
        keepDeleted(neverLeft: neverLeft)
        deleted = true
        waiting?.cancel()
        problem = nil
        return true
    }

    private func keepDeleted(neverLeft: Bool) {
        let note = Note(id: id, day: day, version: page.version, lines: page.lines)
        kept?.keepDeleted(.init(note: note, neverLeft: neverLeft), id: id)
    }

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
        if let split, changes.contains(where: { split.lines.contains($0.line) }) { self.split = nil }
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

    /// What isn't on the server yet waits on this phone too, until it is.
    private func keep() {
        let there = Set(page.lines.map(\.id))
        writtenOn = lines.reduce(into: [:]) { days, line in
            if !line.isBlank, !there.contains(line.id) { days[line.id] = writtenOn[line.id] ?? NudgeDay.of(.now) }
        }
        let words = KeptNotes.Kept(
            note: Note(id: id, day: day, version: page.version, lines: page.lines), lines: lines, unheard: unheard,
            crisisLines: crisisLines, writtenOn: writtenOn)
        kept?.keep(unsent && hasWords ? words : nil, id: id)
    }

    private func changed() {
        edited = true
        unsent = true
        keep()
        rereading?.cancel()
        waiting?.cancel()
        waiting = Task { [clock] in
            try? await clock.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            await self.save()
        }
    }

    private func send(tries: Int) async {
        // Whoever signs in next would send it as theirs.
        guard kept?.isForgotten != true else {
            unsent = false
            return
        }
        let sent = lines.filter { !$0.isBlank }
        guard hasWords else {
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
        // One save says one day for its new lines, so those typed on a later day go in the next one.
        let day = sent.compactMap { writtenOn[$0.id] }.min()
        let now = sent.filter { writtenOn[$0.id] ?? day == day }
        edited = false
        cutOff = false
        sends += 1
        let new = Set(now.filter { line in page.lines.first { $0.id == line.id }?.text != line.text }.map(\.id))
        // Until the answer comes, nothing says whether they need the crisis screen, also when iOS closes the app first.
        let known = unheard
        unheard.formUnion(new)
        // Deleted here before that answer comes, they aren't words from another phone.
        seen.formUnion(new)
        keep()
        let body = Operations.saveOneNote.Input.Body.jsonPayload(
            version: page.version, lines: now.map { .init(id: $0.id, text: $0.text) },
            // Said only when they waited past their day: the server knows today.
            writtenOn: day == NudgeDay.of(.now) ? nil : day)
        do {
            switch try await api.saveOneNote(path: .init(id: id), body: .json(body)) {
            case .ok(let ok):
                let answer = try ok.body.json
                let all = now.count == sent.count
                adopt(try NotePage(answer), words: !edited && all)
                savedHere = true
                if !edited, all { unsent = false }
                // A menu change that didn't get through keeps its toast and Try again.
                if !changeFailed { problem = nil }
                unheard = []
                if answer.crisis { sayCrisis(new) }
                keep()
                guard all else { return await send(tries: 2) }
                rereadSoon()
                return
            case .conflict(let no):
                unheard = known
                switch try? no.body.json.error {
                case .changed where tries > 1:
                    catchUp(try await heard(try await read()))
                    await send(tries: tries - 1)
                    return
                case .note_full: problem = .full
                case .in_recently_deleted: problem = .inRecentlyDeleted
                default: problem = .couldntSave
                }
            case .undocumented(let status, _):
                unheard = known
                if case .failed = Saving.undocumented(status) as Saving.Answer<Saving.Saved> { cutOff = true }
                problem = .couldntSave
            default:
                unheard = known
                problem = .couldntSave
            }
        } catch {
            Self.log.error(
                "PUT /v1/notes/one/:id failed: \(String(describing: Swift.type(of: error)), privacy: .public)")
            if case .failed = Saving.thrown(error) as Saving.Answer<Saving.Saved> { cutOff = true }
            problem = .couldntSave
        }
        // Not saved: the words wait for Try again or the next keystroke.
        edited = true
        keep()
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
    /// line over 2,000 characters comes back in pieces, or another phone changed the note).
    private func adopt(_ read: NotePage, words: Bool) {
        page = read
        seen.formUnion(read.lines.map(\.id))
        let theirs = read.lines.map { Typed($0) }
        guard words, theirs != lines.filter({ !$0.isBlank }) else { return }
        // Words saved elsewhere into a piece end the split's Undo, which would put the old line back over them.
        if let split,
            theirs.contains(where: { line in
                split.lines.contains(line.id) && lines.first { $0.id == line.id }?.text != line.text
            })
        {
            self.split = nil
        }
        lines = NoteText.shown(theirs)
    }

    /// Another phone, or the chat, saved this page since it was read here. A line typed into here keeps its words;
    /// any other line takes the words saved there, or goes if it was deleted there. Lines saved there that this phone
    /// never had join after the line they follow there, so the next save keeps both.
    private func catchUp(_ read: NotePage) {
        lines = Self.sameWords(read, lines) ? NoteText.shown(read.lines.map { Typed($0) }) : merged(read)
        page = read
        seen.formUnion(read.lines.map(\.id))
        edited = true
        unsent = true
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
        return merged.isEmpty ? [Typed()] : merged
    }

    private func rereadSoon() {
        rereading?.cancel()
        rereading = Task { [clock] in
            for wait in Self.rereads {
                try? await clock.sleep(for: wait)
                guard !Task.isCancelled else { return }
                await self.load()
                await self.onReread()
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
