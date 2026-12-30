import Foundation
import Testing

@testable import Nudge

/// Deleting a note with no connection, and bringing it back with Undo (specs/020-offline, "Saving").
@MainActor struct WaitingNoteDeletesTests {
    private let clock = ManualClock()
    private let defaults = UserDefaults(suiteName: "note-deletes-\(UUID().uuidString)")!

    /// The app as it opens: a new one reads what the last one kept.
    private func store(_ server: FakeServer) -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), account: "ana",
            friends: { [] }, defaults: defaults, clock: clock)
    }

    private static func note(_ id: String, _ text: String) -> String {
        #"{"id":"\#(id)","day":"2026-12-21","version":"v1","lines":[{"id":"line-\#(id)","text":"\#(text)","#
            + #""writtenOn":"2026-12-21","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]"#
    }

    private static func saved(_ text: String) -> FakeServer.Answer {
        .json(.ok, note("b", text) + #","crisis":false}"#)
    }

    /// The server's list, which has all three until a delete reaches it.
    private static let list = FakeServer.Answer.json(
        .ok,
        #"{"notes":[\#(["a", "b", "c"].map { note($0, "Words of \($0)") + "}" }.joined(separator: ","))],"more":false}"#
    )
    private static let gone = FakeServer.Answer.json(.noContent, "")
    /// The server was reached and broke, so the delete may have gone through.
    private static let broken = FakeServer.Answer.json(.internalServerError, "{}")

    private func words(_ store: NoteListStore) -> [String] {
        guard case .loaded(let list) = store.state else { return [] }
        return list.notes.map { $0.lines[0].text }
    }

    private func changes(_ server: FakeServer) -> [String] {
        server.requests.filter { $0.method != .get }.map { "\($0.method) \($0.path ?? "")" }
    }

    /// The list read, then its middle note swiped away with no connection, with these words typed in it first.
    private func deleted(_ server: FakeServer, typed: String? = nil) async -> NoteListStore {
        let store = store(server)
        await store.load()
        guard case .loaded(let list) = store.state else { return store }
        if let typed {
            let page = store.page(list.notes[1])
            page.type(typed)
            #expect(await page.delete())
            await store.left(page)
        } else {
            await store.delete(list.notes[1])
        }
        return store
    }

    // Break: a note deleted with no connection back in the list with "Couldn't delete this note"; back once the app
    // opens again; or never deleted on the server.
    @Test func aNoteDeletedWithNoConnectionStaysGone() async {
        let server = FakeServer([Self.list, .offline])
        let first = await deleted(server)
        #expect(first.message?.kind == .deleted("b"))
        #expect(words(first) == ["Words of a", "Words of c"])

        server.answers = [Self.list, .offline, Self.list]
        let later = store(server)
        await later.load()
        #expect(words(later) == ["Words of a", "Words of c"])
        await later.sendUnsent()
        await later.load()
        #expect(words(later) == ["Words of a", "Words of c"] && later.message == nil)

        server.answers = [Self.gone]
        await later.sendUnsent()
        await later.sendUnsent()
        #expect(changes(server) == Array(repeating: "DELETE /v1/notes/one/b", count: 3))
        #expect(KeptNotes(account: "ana", defaults: defaults).deleted.isEmpty)
    }

    // Break: Undo asking the server to restore a note it never deleted, so it says "Couldn't restore your note"; the note
    // back in another place; or deleted anyway once there's a connection.
    @Test func undoOfAWaitingDeleteSendsNothing() async {
        let server = FakeServer([Self.list, .offline])
        let store = await deleted(server)
        await store.undoDelete()
        #expect(words(store) == ["Words of a", "Words of b", "Words of c"] && store.message == nil)
        await store.sendUnsent()
        #expect(changes(server) == ["DELETE /v1/notes/one/b"])
    }

    // Break: a delete whose answer was lost taken off the list by Undo and nothing more, so the note stays in Recently
    // deleted.
    @Test func undoOfADeleteThatMayHaveArrivedRestoresIt() async {
        let server = FakeServer([Self.list, Self.broken])
        let store = await deleted(server)
        #expect(store.message?.kind == .deleted("b"))
        server.answers = [.json(.ok, Self.note("b", "Words of b") + "}")]
        await store.undoDelete()
        #expect(changes(server) == ["DELETE /v1/notes/one/b", "POST /v1/notes/one/b/restore"])
        #expect(words(store) == ["Words of a", "Words of b", "Words of c"])
    }

    // Break: words typed just before the delete lost, so Recently deleted has the note without them; or Undo bringing
    // back the note as it was before them.
    @Test(arguments: [true, false]) func itsWordsGoFirst(undone: Bool) async {
        let server = FakeServer([Self.list, .offline])
        let store = await deleted(server, typed: "Sam got the job")
        #expect(changes(server) == ["PUT /v1/notes/one/b"])
        #expect(words(store) == ["Words of a", "Words of c"])
        if undone {
            await store.undoDelete()
            #expect(words(store) == ["Words of a", "Sam got the job", "Words of c"])
        }
        server.answers = [Self.saved("Sam got the job"), Self.gone]
        await store.sendUnsent()
        let sent = ["PUT /v1/notes/one/b", "PUT /v1/notes/one/b"]
        #expect(changes(server) == (undone ? sent : sent + ["DELETE /v1/notes/one/b"]))
        #expect(server.bodies.last { !$0.isEmpty }?.contains("Sam got the job") == true)
    }

    // Break: Undo while the words are on their way, and the delete still sent after them.
    @Test func undoWhileItsWordsAreSentStopsTheDelete() async {
        let server = FakeServer([Self.list, .offline])
        let store = await deleted(server, typed: "Sam got the job")
        let slow = FakeServer.Held(Self.saved("Sam got the job"))
        server.answers = [.held(slow)]
        let sending = Task { await store.sendUnsent() }
        await slow.sent()
        await store.undoDelete()
        slow.release()
        await sending.value
        #expect(changes(server) == ["PUT /v1/notes/one/b", "PUT /v1/notes/one/b"])
        #expect(words(store) == ["Words of a", "Sam got the job", "Words of c"])
        #expect(store.message == nil)
    }

    // Undo while the delete is out, then words typed, and the restore doesn't get through. Break: the first delete's
    // answer taking those words off the phone, so they're lost when Nudge closes.
    @Test func wordsTypedAfterUndoOutlastTheFirstDelete() async {
        let server = FakeServer([Self.list, .offline])
        let (store, slow, sending) = await undoneWhileSent(Self.gone, server: server)
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        let page = store.page(list.notes[1])
        page.type("New words")
        await page.flush()
        server.answers = [Self.broken]
        slow.release()
        await sending.value
        #expect(changes(server).last == "POST /v1/notes/one/b/restore")
        #expect(KeptNotes(account: "ana", defaults: defaults).all["b"]?.lines.map(\.text) == ["New words"])
    }

    // A menu change on a note whose restore hasn't got through. Break: Try again sending only the change, which a note
    // in Recently deleted refuses each time.
    @Test func aMenuChangeWaitsForTheRestore() async {
        let server = FakeServer([Self.list, Self.broken, Self.broken])
        let store = await deleted(server)
        await store.undoDelete()
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        let page = store.page(list.notes[1])
        server.answers = [.json(.notFound, #"{"error":"not_found"}"#)]
        await page.change([
            .init(line: "line-b", change: NoteLineChange(who: .init(said: "Sam", answer: "not_a_friend")))
        ])
        #expect(page.changeFailed)
        let back = FakeServer.Answer.json(.ok, Self.note("b", "Words of b") + "}")
        server.answers = [back, back]
        await page.tryAgain()
        #expect(changes(server).suffix(2) == ["POST /v1/notes/one/b/restore", "PATCH /v1/notes/lines/line-b"])
        #expect(page.problem == nil)
    }

    // Undo while the delete itself is out: the restore goes once that's answered. Break: the restore there first, so the
    // note ends up in Recently deleted and off the list.
    @Test func undoWhileTheDeleteIsSentRestoresItAfter() async {
        let server = FakeServer([Self.list, .offline])
        let store = await deleted(server)
        let slow = FakeServer.Held(Self.gone)
        server.answers = [.held(slow), .json(.ok, Self.note("b", "Words of b") + "}")]
        let sending = Task { await store.sendUnsent() }
        await slow.sent()
        await store.undoDelete()
        #expect(words(store) == ["Words of a", "Words of b", "Words of c"] && store.message == nil)
        #expect(changes(server).last == "DELETE /v1/notes/one/b")
        slow.release()
        await sending.value
        #expect(changes(server).last == "POST /v1/notes/one/b/restore")
        #expect(words(store) == ["Words of a", "Words of b", "Words of c"] && store.message == nil)
    }

    /// The delete of the middle note being sent, and undone meanwhile. `answer` is what the server says once it's let go.
    private func undoneWhileSent(
        _ answer: FakeServer.Answer, server: FakeServer
    ) async -> (NoteListStore, FakeServer.Held, Task<Void, Never>) {
        let store = await deleted(server)
        let slow = FakeServer.Held(answer)
        server.answers = [.held(slow)]
        let sending = Task { await store.sendUnsent() }
        await slow.sent()
        await store.undoDelete()
        return (store, slow, sending)
    }

    // Deleted, undone, and deleted again before the first delete is answered. Break: the note back in the list, and
    // restored on the server, after you deleted it last.
    @Test func deletedAgainWhileTheFirstDeleteIsSentStaysGone() async {
        let server = FakeServer([Self.list, .offline])
        let (store, slow, sending) = await undoneWhileSent(Self.gone, server: server)
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        await store.delete(list.notes[1])
        slow.release()
        await sending.value
        #expect(words(store) == ["Words of a", "Words of c"])
        #expect(changes(server) == Array(repeating: "DELETE /v1/notes/one/b", count: 2))
        #expect(KeptNotes(account: "ana", defaults: defaults).deleted.isEmpty)
    }

    // The same from the note's own page, while its restore is being sent. Break: the delete sent alongside the restore,
    // which can reach the server first, so the note comes back.
    @Test func deletedFromItsPageWhileItsRestoreIsSentStaysGone() async {
        let server = FakeServer([Self.list, Self.broken])
        let store = await deleted(server)
        let slow = FakeServer.Held(.json(.ok, Self.note("b", "Words of b") + "}"))
        server.answers = [.held(slow)]
        let undoing = Task { await store.undoDelete() }
        await slow.sent()
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        let page = store.page(list.notes[1])
        #expect(await page.delete())
        await store.left(page)
        let sent = ["DELETE /v1/notes/one/b", "POST /v1/notes/one/b/restore"]
        #expect(changes(server) == sent && store.message?.kind == .deleted("b"))
        server.answers = [Self.gone]
        slow.release()
        await undoing.value
        #expect(changes(server) == sent + ["DELETE /v1/notes/one/b"])
        #expect(words(store) == ["Words of a", "Words of c"])
        #expect(KeptNotes(account: "ana", defaults: defaults).deleted.isEmpty)
    }

    // Typed in a note you brought back, before its restore got through. Break: "This note is in Recently deleted" on a
    // note you already restored; or a Try again that does nothing.
    @Test func wordsWaitForTheRestore() async {
        let server = FakeServer([Self.list, Self.broken, Self.broken])
        let store = await deleted(server)
        await store.undoDelete()
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        let page = store.page(list.notes[1])
        page.type("New words")
        await page.flush()
        #expect(!changes(server).contains("PUT /v1/notes/one/b"))
        server.answers = [.json(.ok, Self.note("b", "Words of b") + "}"), Self.saved("New words")]
        await page.tryAgain()
        #expect(changes(server).suffix(2) == ["POST /v1/notes/one/b/restore", "PUT /v1/notes/one/b"])
        #expect(page.problem == nil && !page.unsent)
    }

    // Undone while the delete is being sent, and that never left the phone. Break: a restore of a note that was never
    // deleted, which fails and takes it off the list.
    @Test func undoOfADeleteThatNeverLeftKeepsTheNote() async {
        let server = FakeServer([Self.list, .offline])
        let (store, slow, sending) = await undoneWhileSent(.offline, server: server)
        slow.release()
        await sending.value
        #expect(words(store) == ["Words of a", "Words of b", "Words of c"] && store.message == nil)
        #expect(changes(server) == Array(repeating: "DELETE /v1/notes/one/b", count: 2))
    }

    // Another note deleted while the first one's restore still has to go. Break: its Undo gone from the screen.
    @Test func aRestoreLeavesAnotherNotesUndo() async {
        let server = FakeServer([Self.list, .offline])
        let (store, slow, sending) = await undoneWhileSent(Self.gone, server: server)
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        server.answers = [.offline]
        await store.delete(list.notes[0])
        #expect(store.message?.kind == .deleted("a"))
        server.answers = [.json(.ok, Self.note("b", "Words of b") + "}")]
        slow.release()
        await sending.value
        #expect(changes(server).contains("POST /v1/notes/one/b/restore"))
        #expect(store.message?.kind == .deleted("a"))
    }

    // Nudge closed before the restore went out: the note is on the list when it opens, and restored. Break: the Undo lost,
    // so the note stays in Recently deleted.
    @Test func undoOutlastsClosingNudge() async {
        let server = FakeServer([Self.list, Self.broken])
        let first = await deleted(server)
        await first.undoDelete()
        #expect(words(first) == ["Words of a", "Words of b", "Words of c"] && first.message == nil)

        // The server did delete it, so its list doesn't have it.
        let without = FakeServer.Answer.json(
            .ok, #"{"notes":[\#(Self.note("a", "Words of a"))}],"more":false}"#)
        server.answers = [without]
        let later = store(server)
        await later.load()
        #expect(words(later).contains("Words of b"))
        server.answers = [.json(.ok, Self.note("b", "Words of b") + "}")]
        await later.sendUnsent()
        #expect(changes(server).last == "POST /v1/notes/one/b/restore" && words(later).contains("Words of b"))
        #expect(KeptNotes(account: "ana", defaults: defaults).deleted.isEmpty)
    }

    // The restore refused for good, while the list was being read. Break: that read dropped, so what's new on the server
    // never shows.
    @Test func aRefusedRestoreReadsTheListAgain() async {
        let server = FakeServer([Self.list, Self.broken])
        let store = await deleted(server)
        await store.undoDelete()
        let slow = FakeServer.Held(Self.list)
        server.answers = [.held(slow), .json(.notFound, #"{"error":"not_found"}"#)]
        let reading = Task { await store.load() }
        await slow.sent()
        let new = FakeServer.Answer.json(
            .ok, #"{"notes":[\#(Self.note("d", "Words of d"))}],"more":false}"#)
        server.then(new)
        await store.sendUnsent()
        slow.release()
        await reading.value
        #expect(words(store) == ["Words of d"])
        #expect(store.message?.kind == .couldntRestore("b"))
    }

    // Two deletes waiting, and Undo of one while the other is sent. Break: the one you undid deleted anyway.
    @Test func undoWhileAnotherDeleteIsSentKeepsIt() async {
        let server = FakeServer([Self.list, .offline, .offline])
        let store = store(server)
        await store.load()
        guard case .loaded(let list) = store.state else { return #expect(Bool(false)) }
        for note in list.notes.prefix(2) { await store.delete(note) }
        #expect(store.message?.kind == .deleted("b"))
        let slow = FakeServer.Held(Self.gone)
        server.answers = [.held(slow), Self.gone]
        let sending = Task { await store.sendUnsent() }
        await slow.sent()
        await store.undoDelete()
        slow.release()
        await sending.value
        #expect(words(store) == ["Words of b", "Words of c"])
        #expect(changes(server) == ["a", "b", "a"].map { "DELETE /v1/notes/one/\($0)" })
    }

    // Break: a delete the server refuses later leaving the note gone here and still there, with nothing to say so.
    @Test func aDeleteRefusedLaterComesBack() async {
        let server = FakeServer([Self.list, .offline])
        let store = await deleted(server)
        server.answers = [.json(.badRequest, #"{"error":"bad_request"}"#)]
        await store.sendUnsent()
        #expect(words(store) == ["Words of a", "Words of b", "Words of c"])
        guard case .couldntDelete(let note)? = store.message?.kind else { return #expect(Bool(false)) }
        #expect(note.id == "b")
    }

    // Break: signing out losing a delete without asking; or the delete sent after you sign out anyway.
    @Test func signingOutAsksAboutADeleteToo() async {
        let server = FakeServer([Self.list, .offline])
        let store = await deleted(server)
        #expect(await store.sendBeforeSignOut() == .unsaved(1))
        store.forget()
        let sent = changes(server).count
        await store.sendUnsent()
        #expect(changes(server).count == sent)
        #expect(KeptNotes(account: "ana", defaults: defaults).deleted.isEmpty)
    }
}
