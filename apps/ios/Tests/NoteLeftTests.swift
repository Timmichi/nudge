import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Leaving a note's own page, and deleting a note with Undo, from its page or by swiping its row (spec 015, item 9).
@MainActor struct NoteLeftTests {
    private let clock = ManualClock()

    private func store(_ server: FakeServer) -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }),
            account: UUID().uuidString, friends: { [] }, clock: clock)
    }

    private static func json(_ id: String, _ text: String) -> String {
        #"{"id":"\#(id)","day":"2026-12-21","version":"v1","lines":[{"id":"line-\#(id)","text":"\#(text)","#
            + #""writtenOn":"2026-12-21","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]"#
    }

    private static func saved(_ id: String, _ text: String) -> FakeServer.Answer {
        .json(.ok, json(id, text) + #","crisis":false}"#)
    }

    private static let list = FakeServer.Answer.json(
        .ok,
        #"{"notes":[\#(["a", "b", "c"].map { json($0, "Words of \($0)") + "}" }.joined(separator: ","))],"more":false}"#
    )

    /// The server's no, which trying later won't change.
    private static let refused = FakeServer.Answer.json(.badRequest, #"{"error":"bad_request"}"#)

    private func notes(_ store: NoteListStore) -> [Note] {
        guard case .loaded(let list) = store.state else { return [] }
        return list.notes
    }

    private func sent(_ server: FakeServer) -> [String] { server.requests.map { "\($0.method) \($0.path ?? "")" } }

    /// The list read, and its middle note opened.
    private func opened(_ server: FakeServer) async -> (NoteListStore, NotePageStore) {
        let store = store(server)
        await store.load()
        return (store, store.page(notes(store)[1]))
    }

    // Break: the list showing the old words until the save and the next read are back.
    @Test func theListShowsTheNewWordsAtOnce() async {
        let saving = FakeServer.Held(Self.saved("b", "Priya got the job"))
        let server = FakeServer([Self.list, .held(saving)])
        let (store, page) = await opened(server)
        page.type("Priya got the job")
        let leaving = Task { await store.left(page) }
        await saving.sent()
        #expect(notes(store).map { $0.lines[0].text } == ["Words of a", "Priya got the job", "Words of c"])
        saving.release()
        await leaving.value
        #expect(store.unsaved.isEmpty)
    }

    // Break: a save that fails on the way out going with the screen, so the words are lost and nothing says so; or a
    // second such note replacing the first.
    @Test func notesLeftUnsavedAreKept() async {
        let server = FakeServer([Self.list, .offline, .offline, .offline, .offline])
        let (store, b) = await opened(server)
        let a = store.page(notes(store)[0])
        for page in [a, b] {
            page.type("Noah is back")
            await store.left(page)
        }
        #expect(Set(store.unsaved.map(\.id)) == ["a", "b"])
        #expect(store.page(notes(store)[1]) === b)
        // Opened again and saved: the list lets it go.
        server.answers = [Self.saved("b", "Noah is back"), .offline]
        await b.save()
        await store.left(b)
        #expect(store.unsaved.map(\.id) == ["a"])
    }

    // Break: the note deleted before the words still waiting for the pause are saved, or left trying to save into it,
    // so the list says "Couldn't save your note" where it should say "Deleted"; or Undo putting it back elsewhere.
    @Test func deletingSavesFirstAndUndoPutsItBackInItsPlace() async {
        let server = FakeServer([Self.list, Self.saved("b", "Priya got the job"), .json(.noContent, "")])
        let (store, page) = await opened(server)
        page.type("Priya got the job")
        #expect(await page.delete())
        await store.left(page)
        #expect(sent(server).suffix(2) == ["PUT /v1/notes/one/b", "DELETE /v1/notes/one/b"])
        #expect(store.message?.kind == .deleted("b"))
        #expect(store.unsaved.isEmpty)
        #expect(notes(store).map(\.id) == ["a", "c"])
        server.then(.json(.ok, Self.json("b", "Priya got the job") + "}"))
        await store.undoDelete()
        #expect(sent(server).last == "POST /v1/notes/one/b/restore")
        #expect(notes(store).map(\.id) == ["a", "b", "c"])
        #expect(store.message == nil)
    }

    // Break: Delete note sent while the server won't take the typed words, so Restore can't bring them back; or a delete
    // the server refused left on the list as "Couldn't save your note".
    @Test func aDeleteThatFailsIsSaidOnTheNoteOnly() async {
        let server = FakeServer([Self.list, Self.refused])
        let (store, page) = await opened(server)
        page.type("Priya got the job")
        #expect(await page.delete() == false)
        #expect(!sent(server).contains("DELETE /v1/notes/one/b"))
        #expect(page.problem == .couldntSave)
        server.answers = [Self.saved("b", "Priya got the job"), Self.refused]
        #expect(await page.delete() == false)
        #expect(page.problem == .couldntDelete)
        await store.left(page)
        #expect(store.unsaved.isEmpty)
        #expect(store.message == nil)
    }

    // Break: a note deleted while the list is first read dropping that read, so the tab spins for good.
    @Test func aNoteDeletedBeforeTheListIsReadStillReadsIt() async {
        let first = FakeServer.Held(Self.list)
        let server = FakeServer([.held(first), .json(.noContent, ""), Self.list])
        let store = store(server)
        let reading = Task { await store.load() }
        await first.sent()
        let page = store.page(Note(id: "d", day: "2026-12-21", version: "v1", lines: []))
        #expect(await page.delete())
        await store.left(page)
        first.release()
        await reading.value
        #expect(notes(store).map(\.id) == ["a", "b", "c"])
    }

    // Break: "Couldn't restore your note" staying for good, or its Try again doing nothing.
    @Test func aFailedUndoCanBeTriedAgainAndGoesAway() async {
        let server = FakeServer([Self.list, .json(.noContent, ""), .offline, .offline])
        let (store, page) = await opened(server)
        #expect(await page.delete())
        await store.left(page)
        await store.undoDelete()
        #expect(store.message?.kind == .couldntRestore("b"))
        await store.undoDelete()
        #expect(sent(server).filter { $0.hasPrefix("POST ") }.count == 2)
        await clock.waitForSleepers(3)
        clock.advance(by: NudgeMotion.undoWindow)
        #expect(await eventually { store.message == nil })
    }

    // Break: a cleared note saved with no words a moment later, so they're gone for good with nothing to bring them
    // back; or left as an empty row, or gone without Undo.
    @Test func aNoteLeftWithNoWordsIsDeletedWithUndo() async {
        let server = FakeServer([Self.list, .json(.noContent, "")])
        let (store, page) = await opened(server)
        page.type("")
        await page.flush()
        #expect(sent(server).count == 1)
        #expect(page.problem == nil)
        await store.left(page)
        #expect(sent(server).suffix(1) == ["DELETE /v1/notes/one/b"])
        #expect(!sent(server).contains { $0.hasPrefix("PUT ") })
        #expect(store.message?.kind == .deleted("b"))
        #expect(notes(store).map(\.id) == ["a", "c"])
        server.then(.json(.ok, Self.json("b", "Words of b") + "}"))
        await store.undoDelete()
        #expect(notes(store).map { $0.lines[0].text } == ["Words of a", "Words of b", "Words of c"])
    }

    // Break: a cleared note the server won't delete gone from the list, or still said as "Couldn't save your note".
    @Test func aClearedNoteThatCantBeDeletedComesBackWithItsWords() async {
        let server = FakeServer([Self.list, Self.refused])
        let (store, page) = await opened(server)
        page.type("")
        await store.left(page)
        #expect(notes(store).map { $0.lines[0].text } == ["Words of a", "Words of b", "Words of c"])
        #expect(store.unsaved.isEmpty)
        #expect(store.page(notes(store)[1]).lines.first?.text == "Words of b")
        server.then(.json(.noContent, ""))
        await store.deleteAgain()
        #expect(store.message?.kind == .deleted("b"))
        #expect(notes(store).map(\.id) == ["a", "c"])
    }

    // Break: words typed on a note's screen whose save got through while its answer was lost, so the crisis screen
    // never shows for them.
    @Test func aLostAnswersCrisisScreenStillShows() async {
        let server = FakeServer([Self.list, .offline])
        let (store, page) = await opened(server)
        page.type("I want to die")
        await page.save()
        #expect(!page.crisisShown)
        let there = Self.json("b", "I want to die")
        server.answers = [
            .json(.conflict, #"{"error":"changed"}"#), .json(.ok, there + "}"),
            .json(.ok, there + #","crisis":true}"#), .json(.ok, there + #","crisis":false}"#),
        ]
        page.type("I want to die\nNoah is back")
        await page.save()
        #expect(page.crisisShown)
        #expect(server.bodies.last?.contains("Noah is back") == true)
        // The words already there went back by themselves: that's the answer that says so.
        #expect(server.bodies.dropLast().last?.contains("Noah is back") == false)
        _ = store
    }

    // Break: a note grown past the lines the server takes saying "Couldn't save · Try again", which never works.
    @Test func aNoteGrownTooLongSaysItsFull() async {
        let server = FakeServer([Self.list])
        let (store, page) = await opened(server)
        page.type(String(repeating: "a\n", count: 1001))
        await page.save()
        #expect(page.problem == .full)
        #expect(sent(server).count == 1)
        _ = store
    }

    // Break: a row swiped away still in the list until the server answers, gone without Undo, or its last words not
    // saved before it goes.
    @Test func swipingARowAwayDeletesTheNoteWithUndo() async {
        let deleting = FakeServer.Held(.json(.noContent, ""))
        let server = FakeServer([Self.list, .held(deleting)])
        let store = store(server)
        await store.load()
        let b = notes(store)[1]
        let swiping = Task { await store.delete(b) }
        await deleting.sent()
        #expect(notes(store).map(\.id) == ["a", "c"])
        deleting.release()
        await swiping.value
        #expect(sent(server).last == "DELETE /v1/notes/one/b")
        #expect(store.message?.kind == .deleted("b"))
        server.then(.json(.ok, Self.json("b", "Words of b") + "}"))
        await store.undoDelete()
        #expect(notes(store).map(\.id) == ["a", "b", "c"])
    }

    // Break: a note swiped away whose newest words the server won't take deleted without them, so Restore can't bring them
    // back; or its row staying gone though it's still on the server.
    @Test func swipingAwayANoteThatCantBeSavedKeepsItsWords() async {
        let server = FakeServer([Self.list, Self.refused, .offline, Self.refused])
        let (store, page) = await opened(server)
        page.type("Priya got the job")
        await store.left(page)
        await store.delete(notes(store)[1])
        #expect(!sent(server).contains { $0.hasPrefix("DELETE ") })
        #expect(notes(store).map { $0.lines[0].text } == ["Words of a", "Priya got the job", "Words of c"])
        guard case .couldntDelete(let note)? = store.message?.kind else { return #expect(Bool(false)) }
        #expect(note.id == "b")
        server.answers = [Self.saved("b", "Priya got the job"), .json(.noContent, "")]
        await store.deleteAgain()
        #expect(store.message?.kind == .deleted("b"))
        #expect(notes(store).map(\.id) == ["a", "c"])
    }

    // Break: a note deleted elsewhere, with words typed here since, never leaving the list: each Delete says it couldn't.
    @Test func aNoteDeletedOnAnotherPhoneCanBeDeletedHere() async {
        let inBin = FakeServer.Answer.json(.conflict, #"{"error":"in_recently_deleted"}"#)
        let server = FakeServer([Self.list, inBin, Self.list])
        let (store, page) = await opened(server)
        page.type("Priya got the job")
        await store.left(page)
        server.answers = [inBin, .json(.noContent, "")]
        await store.delete(notes(store)[1])
        #expect(store.message?.kind == .deleted("b"))
        #expect(notes(store).map(\.id) == ["a", "c"])
    }

    // Break: a note deleted right after words that need the crisis screen, and the screen going with it.
    @Test(arguments: [true, false]) func aDeletedNotesLastWordsStillShowTheCrisisScreen(swiped: Bool) async {
        let server = FakeServer([Self.list, .offline, Self.list])
        let (store, page) = await opened(server)
        page.type("I want to die")
        if swiped { await store.left(page) }
        server.answers = [.json(.ok, Self.json("b", "I want to die") + #","crisis":true}"#), .json(.noContent, "")]
        if swiped {
            await store.delete(notes(store)[1])
        } else {
            #expect(await page.delete())
            await store.left(page)
        }
        #expect(store.message?.kind == .deleted("b"))
        #expect(store.crisisShown)
    }
}
