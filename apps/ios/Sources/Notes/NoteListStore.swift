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

/// Your notes as one running list, newest first (spec 015), and the pages opened from it. A note is written and changed on
/// its own page (`NotePageStore`); one left before its words are saved shows here with them, and stays open until they are.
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
    /// What the pill at the top says.
    private(set) var message: Message?
    /// A note left before its save answered has words about suicide or self-harm.
    var crisisShown = false
    /// While signing out, whether one does: the button shows the screen, as the list is behind Settings.
    private var crisisAtSignOut: Bool?

    struct Message: Equatable {
        enum Kind: Equatable {
            /// A note deleted, by its id: Undo brings it back.
            case deleted(String)
            /// Undo didn't get through.
            case couldntRestore(String)
            /// A note couldn't be deleted: it's back in the list.
            case couldntDelete(Note)
            /// A note search found couldn't be read.
            case couldntOpen
        }

        let id = UUID()
        let kind: Kind
    }

    /// Reads started. One that ends shows only if nothing newer has: a later read, or a change here.
    private var reads = 0
    private var shown = 0
    private var lastChange = 0
    /// The last read of the newest notes started.
    private var lastLoad = 0
    private var rereading: Task<Void, Never>?
    /// The notes above and below each one taken off the list, so Undo puts it back in the same place.
    private var wasBetween: [String: (above: String?, below: String?)] = [:]
    /// The pages left with words still being sent, or that couldn't be saved, in the order they were left. Opening one
    /// again gives back the same page with its words, so a note never has two at once.
    private var open: [NotePageStore] = []
    /// The page on screen.
    private(set) var showing: NotePageStore?
    /// Notes changed, deleted or put back here so far: with each, search looks again.
    private(set) var changes = 0

    /// Search, for this list's notes.
    let search: NoteSearch
    private let api: Client
    private let lastUpdated: LastUpdated
    private let kept: KeptNotes
    private let friends: () -> [FriendItem]
    private let clock: any Clock<Duration>
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// - Parameters:
    ///   - account: who's signed in, so the words kept on this phone are theirs alone.
    ///   - friends: your friends, for the names in words not saved yet.
    ///   - lastUpdated: told how each read of the list went.
    init(
        api: Client, account: String, friends: @escaping () -> [FriendItem], defaults: UserDefaults = .standard,
        clock: any Clock<Duration> = ContinuousClock(), lastUpdated: LastUpdated = LastUpdated()
    ) {
        self.api = api
        self.lastUpdated = lastUpdated
        search = NoteSearch(api: api)
        self.friends = friends
        self.clock = clock
        kept = KeptNotes(account: account, defaults: defaults)
    }

    /// The notes read so far; nil until the first read.
    private var list: Notes? { if case .loaded(let list) = state { list } else { nil } }

    /// No notes at all, so the tab shows what to write.
    var isFirstTime: Bool { list == Notes(notes: [], more: false) }

    // MARK: Reading

    /// Reads the newest notes. Older ones already read stay, so the list never jumps shorter.
    func load(whole: Bool = false) async {
        reads += 1
        let read = reads
        lastLoad = read
        lastUpdated.started(.notes)
        defer { lastUpdated.ended(.notes) }
        do {
            let fresh = try await page(before: nil)
            guard read > shown, read > lastChange else { return }
            lastUpdated.answered(.notes)
            // The first answer replaces the copy, which may still have notes deleted since.
            let onCopy = shown == 0
            shown = read
            moreFailed = false
            state = .loaded(whole || onCopy ? fresh : Self.joined(fresh, list))
            placeWaiting()
        } catch {
            guard !Task.isCancelled, read > shown else { return }
            // A newer read on its way says how it went itself.
            if read == lastLoad { lastUpdated.missed(.notes) }
            guard read > lastChange else { return }
            Self.log.error("GET /v1/notes/list failed: \(String(describing: type(of: error)), privacy: .public)")
            // The end of the list, or of the copy, waits for this read, so it offers Try again.
            if whole || shown == 0 { moreFailed = true }
            // A list already showing stays as it is.
            let opened = await openSaved()
            if !opened { state = .failed }
        }
    }

    /// Shows the list as this phone last read it, when none is showing (specs/020-offline, "Opening"). The server's
    /// answer replaces it. False with nothing to show.
    @discardableResult func openSaved() async -> Bool {
        guard list == nil else { return true }
        let copy = try? await SavedCopy.$reading.withValue(true) { try await page(before: nil) }
        guard list == nil else { return true }
        guard let copy else { return false }
        state = .loaded(copy)
        lastUpdated.opened(.notes)
        placeWaiting()
        return true
    }

    /// What was just read doesn't have the words the server hasn't got yet, nor a note Undo brought back.
    private func placeWaiting() {
        for (id, note) in kept.deleted
        where note.undone == true && list?.notes.contains(where: { $0.id == id }) == false {
            place(note.note)
        }
        for page in open where page.unsent && page.hasWords { place(page.note) }
    }

    /// The next notes back, after the last one showing.
    func loadMore() async {
        moreFailed = false
        // The copy's older notes come with the server's list, which replaces it.
        guard let list, shown > 0 else { return await load() }
        guard list.more, let last = list.notes.last else { return }
        reads += 1
        let read = reads
        do {
            let older = try await page(before: last.id)
            // A note deleted, put back or saved here since: this answer may be from before it.
            guard read > lastChange else { return await loadMore() }
            // The list ends on another note now: its own end reads from there.
            guard var now = self.list, now.notes.last?.id == last.id else { return }
            // One put back here meanwhile, or moved by another phone, never shows twice.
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
        // The server, or the copy, doesn't know about the ones deleted here yet.
        let notes = try body.notes.map { try Note($0) }.filter { !kept.isGone($0.id) }
        return Notes(notes: notes, more: body.more)
    }

    /// The newest notes just read, then the older ones already here.
    private static func joined(_ fresh: Notes, _ here: Notes?) -> Notes {
        guard fresh.more, let here, let last = here.notes.lastIndex(where: { $0.id == fresh.notes.last?.id }) else {
            return fresh
        }
        return Notes(notes: fresh.notes + here.notes[(last + 1)...], more: here.more)
    }

    // MARK: Changing

    /// Puts a note new here, changed or restored, in its place in the list. A new one goes above the others of its day.
    func put(_ note: Note) {
        lastChange = reads
        changes += 1
        place(note)
    }

    private func place(_ note: Note) {
        guard var list else { return }
        let at = list.notes.firstIndex { $0.id == note.id }
        if let at { list.notes.remove(at: at) }
        if !note.lines.isEmpty {
            let was = wasBetween[note.id]
            let spot =
                at ?? list.notes.firstIndex { $0.id == was?.below }
                ?? list.notes.firstIndex { $0.id == was?.above }.map { $0 + 1 }
                ?? list.notes.firstIndex { $0.day <= note.day }
            // Older than all that's read: it comes with the rest, further down.
            if let spot { list.notes.insert(note, at: spot) } else if !list.more { list.notes.append(note) }
        }
        state = .loaded(list)
        wasBetween[note.id] = nil
    }

    /// Takes a deleted note off the list at once.
    func remove(_ id: String) {
        lastChange = reads
        changes += 1
        guard var list, let at = list.notes.firstIndex(where: { $0.id == id }) else { return }
        wasBetween[id] = (list.notes[..<at].last?.id, list.notes[(at + 1)...].first?.id)
        list.notes.remove(at: at)
        state = .loaded(list)
    }

    // MARK: A note's own page

    /// The notes left whose words didn't save, newest first.
    var unsaved: [NotePageStore] { open.filter { $0.problem != nil }.sorted { $0.day > $1.day } }

    /// The note a found line is on: from the list, or read when it's further back.
    func note(_ id: String) async -> Note? {
        // One with words not saved yet is only here.
        if let here = open.first(where: { $0.id == id })?.note ?? list?.notes.first(where: { $0.id == id }) {
            return here
        }
        guard !kept.isGone(id) else {
            show(.couldntOpen)
            return nil
        }
        let read = { [api] in try Note(await api.getOneNote(path: .init(id: id)).ok.body.json) }
        do {
            return try await read()
        } catch {
            guard !Task.isCancelled else { return nil }
            Self.log.error("GET /v1/notes/one/:id failed: \(String(describing: type(of: error)), privacy: .public)")
            // Opened on this phone before. A deleted one's copy is gone.
            if let copy = try? await SavedCopy.$reading.withValue(true, operation: { try await read() }) { return copy }
            show(.couldntOpen)
            return nil
        }
    }

    /// The page to open for a note: the one left with words not saved yet, or a new one.
    func page(_ note: Note) -> NotePageStore {
        let page = openPage(note)
        showing = page
        return page
    }

    /// A blank page to write a new note on, or one that starts with an example's words.
    /// - Parameter starter: a friend's name to start the first line, which on its own isn't a note.
    func newPage(_ words: String = "", starter: String? = nil) -> NotePageStore {
        let page = make(
            Note(id: UUID().uuidString.lowercased(), day: NudgeDay.of(.now), version: nil, lines: []), isNew: true)
        page.starter = starter
        page.type(starter ?? words)
        showing = page
        return page
    }

    private func openPage(_ note: Note) -> NotePageStore { open.first { $0.id == note.id } ?? make(note) }

    private func make(_ note: Note, isNew: Bool = false) -> NotePageStore {
        let page = NotePageStore(api: api, note: note, isNew: isNew, kept: kept, friends: friends, clock: clock)
        // Once it's left, the list reads itself again.
        page.onReread = { [weak self, weak page] in
            if let self, let page, self.showing === page { await self.load() }
        }
        return page
    }

    /// Back from a note: the list shows its words at once, while the last of them are sent. One left with no words is
    /// deleted, as its words last were, with Undo; a new one with none leaves nothing.
    func left(_ page: NotePageStore) async {
        page.isNew = false
        if showing === page { showing = nil }
        if page.deleted {
            open.removeAll { $0 === page }
            remove(page.id)
            takeCrisis(page)
            show(.deleted(page.id))
            return await readIfBehind()
        }
        guard page.hasWords else {
            if page.isThere { return await delete(page) }
            open.removeAll { $0 === page }
            return remove(page.id)
        }
        if !isOpen(page) { open.append(page) }
        put(page.note)
        await finish(page)
        rereadSoon()
        await load()
    }

    /// Sends what's still only on this phone: a note left with no signal, or one iOS closed the app on. Words that still
    /// don't get through keep their pill.
    func sendUnsent() async {
        // Before their words, which a note in Recently deleted can't take.
        for id in kept.deleted.keys.sorted() { await restoreUndone(id) }
        for words in kept.all.values
        where showing?.id != words.note.id && !open.contains(where: { $0.id == words.note.id })
            && !kept.isGone(words.note.id)
        {
            let page = make(words.note)
            open.append(page)
            put(page.note)
        }
        // The list shows while they're on their way.
        if list == nil, !open.isEmpty { await load() }
        for page in open where showing !== page { await finish(page) }
        for id in kept.deleted.keys.sorted() {
            // Undo may have been tapped while the one before it was sent.
            guard let gone = kept.deleted[id], kept.isGone(id), !kept.deletesOut.contains(id) else { continue }
            await delete(make(gone.note), again: true)
        }
    }

    /// Sends the last words of a page that's been left. One that couldn't save them stays open.
    private func finish(_ page: NotePageStore) async {
        await page.finish()
        // Opened again, or deleted, while they were on their way.
        guard showing !== page, isOpen(page) else { return }
        if page.problem == nil { open.removeAll { $0 === page } }
        takeCrisis(page)
        put(page.note)
    }

    /// The crisis screen a page would have shown, had it still been open, shows over the list.
    private func takeCrisis(_ page: NotePageStore) {
        guard page.crisisShown else { return }
        page.crisisShown = false
        if crisisAtSignOut == nil { crisisShown = true } else { crisisAtSignOut = true }
    }

    private func isOpen(_ page: NotePageStore) -> Bool { open.contains { $0 === page } }

    /// Before signing out: a note not saved yet is sent while it still can be, for up to 5 seconds, along with `others`.
    /// Answers what has to come first, if anything. One still on its way then goes on.
    func sendBeforeSignOut(with others: @escaping @MainActor () async -> Void = {}) async -> SignOut.First? {
        crisisAtSignOut = false
        defer { crisisAtSignOut = nil }
        let limit = Task { [clock] in try? await clock.sleep(for: .seconds(5)) }
        Task {
            async let rest: Void = others()
            await sendUnsent()
            await rest
            limit.cancel()
        }
        await limit.value
        if crisisAtSignOut == true { return .crisis }
        let unsaved = unsavedCount
        return unsaved == 0 ? nil : .unsaved(unsaved)
    }

    /// Notes with words or a delete the server doesn't have yet.
    var unsavedCount: Int { Set(kept.all.keys).union(kept.deleted.keys).count }

    /// What isn't saved goes from this phone, and is never sent.
    func forget() {
        open = []
        kept.forget()
    }

    // MARK: Deleting

    /// A row swiped away.
    func delete(_ note: Note) async { await delete(openPage(note)) }

    /// - Parameter again: one deleted earlier with no connection, which Undo already showed for.
    private func delete(_ page: NotePageStore, again: Bool = false) async {
        open.removeAll { $0 === page }
        remove(page.id)
        // Deleted again after Undo, with the first delete or its restore still out: that sees to it once it's answered.
        guard !kept.deletesOut.contains(page.id) else {
            let neverLeft = kept.deleted[page.id]?.neverLeft ?? true
            kept.keepDeleted(.init(note: page.note, neverLeft: neverLeft), id: page.id)
            return show(.deleted(page.id))
        }
        let gone = await page.delete()
        takeCrisis(page)
        if kept.deleted[page.id]?.undone == true {
            await restoreUndone(page.id)
        } else if gone {
            // Again, for a list read before the delete got through.
            remove(page.id)
            if !again { show(.deleted(page.id)) }
        } else if !page.takenBack, !page.note.lines.isEmpty {
            // Words that couldn't be saved stay with their page, as they would be lost with it.
            if page.hasWords, page.unsent { open.append(page) }
            put(page.note)
            show(.couldntDelete(page.note))
        }
        // One sent again goes just before a read of the list.
        if !again { await readIfBehind() }
    }

    /// Try again on "Couldn't delete this note".
    func deleteAgain() async {
        guard case .couldntDelete(let note)? = message?.kind else { return }
        message = nil
        await delete(note)
    }

    /// Undo on "Deleted", and Try again when that didn't get through: the note comes back from Recently deleted, in its
    /// old place.
    func undoDelete() async {
        guard let shown = message else { return }
        switch shown.kind {
        case .deleted(let id), .couldntRestore(let id): await restore(id, shown)
        case .couldntDelete, .couldntOpen: break
        }
    }

    private func restore(_ id: String, _ shown: Message?) async {
        do {
            if var waited = kept.deleted[id] {
                waited.undone = true
                kept.keepDeleted(waited.neverLeft ? nil : waited, id: id)
                put(waited.note)
            } else {
                put(try Note(await api.restoreOneNote(path: .init(id: id)).ok.body.json))
            }
            // Its words that waited with it are only here.
            if let words = kept.all[id] {
                let page = openPage(words.note)
                if !isOpen(page) { open.append(page) }
                put(page.note)
            }
            if message == shown { message = nil }
            await restoreUndone(id)
            await readIfBehind()
        } catch {
            Self.log.error(
                "POST /v1/notes/one/:id/restore failed: \(String(describing: type(of: error)), privacy: .public)")
            if message == shown { show(.couldntRestore(id)) }
        }
    }

    /// Restores a note whose delete was undone after the server may have got it. With no answer it waits, as a delete
    /// does. One still on its way goes first: a restore sent now could get there before it and change nothing.
    private func restoreUndone(_ id: String) async {
        guard kept.deleted[id]?.undone == true, !kept.deletesOut.contains(id) else { return }
        kept.deletesOut.insert(id)
        let answer = await sendRestore(id).waitingForSignIn
        kept.deletesOut.remove(id)
        // Signed out meanwhile.
        guard let waited = kept.deleted[id] else { return }
        // Deleted again meanwhile.
        guard waited.undone == true else { return await delete(make(waited.note), again: true) }
        switch answer {
        case .saved(let note):
            kept.keepDeleted(nil, id: id)
            // Words typed since are newer.
            if kept.all[id] == nil { put(note) }
        case .refused(let reason):
            kept.keepDeleted(nil, id: id)
            guard reason != Saving.unreadable else { break }
            remove(id)
            show(.couldntRestore(id))
        case .failed: break
        }
        await readIfBehind()
    }

    private func sendRestore(_ id: String) async -> Saving.Answer<Note> {
        do {
            switch try await api.restoreOneNote(path: .init(id: id)) {
            case .ok(let ok): return .saved(try Note(ok.body.json))
            case .unauthorized: return .refused("unauthorized")
            case .notFound: return .refused("not_found")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch {
            Self.log.error(
                "POST /v1/notes/one/:id/restore failed: \(String(describing: type(of: error)), privacy: .public)")
            return Saving.thrown(error)
        }
    }

    /// Shows a message for as long as other Undos show. A note that couldn't be restored still waits in Settings →
    /// Recently deleted.
    private func show(_ kind: Message.Kind) {
        let shown = Message(kind: kind)
        message = shown
        Task { [clock] in
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if self.message == shown { self.message = nil }
        }
    }

    /// A change drops the reads already out. If the list was waiting for one of those, or is still the copy, it's read
    /// again.
    private func readIfBehind() async {
        let dropped = lastLoad > shown && lastLoad <= lastChange
        if shown == 0 || dropped { await load() }
    }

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
