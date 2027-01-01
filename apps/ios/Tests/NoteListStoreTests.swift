import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Notes as one running list (spec 015): newest first, with a new note at its top as soon as its page closes.
@MainActor struct NoteListStoreTests {
    private let clock = ManualClock()

    private func store(_ server: FakeServer, lastUpdated: LastUpdated = LastUpdated()) -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }),
            account: UUID().uuidString, friends: { [] }, clock: clock, lastUpdated: lastUpdated)
    }

    /// A note of one line, "Words of <id>", with its friends tagged.
    private static func note(_ id: String, day: String = "2026-12-21", about friends: [String] = []) -> String {
        let tags = friends.map { #"{"friendId":"\#($0)","state":"auto"}"# }.joined(separator: ",")
        return #"{"id":"\#(id)","day":"\#(day)","version":"v1","lines":[{"id":"line-\#(id)","text":"Words of \#(id)","#
            + #""writtenOn":"\#(day)","tags":[\#(tags)],"unsure":[],"me":null,"dates":[],"known":null}]}"#
    }

    private static func list(_ notes: [String], more: Bool = false) -> FakeServer.Answer {
        .json(.ok, #"{"notes":[\#(notes.joined(separator: ","))],"more":\#(more)}"#)
    }

    /// The answer to a page's save, with its words as they are now.
    private static func answer(_ page: NotePageStore, crisis: Bool = false) -> String {
        let line = page.lines[0]
        return
            #"{"crisis":\#(crisis),"id":"\#(page.id)","day":"\#(page.day)","version":"v1","lines":[{"id":"\#(line.id)","#
            + #""text":"\#(line.text)","writtenOn":"\#(page.day)","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]}"#
    }

    private func ids(_ store: NoteListStore) -> [String]? {
        guard case .loaded(let list) = store.state else { return nil }
        return list.notes.map(\.id)
    }

    private func sent(_ server: FakeServer) -> [String] { server.requests.map { "\($0.method) \($0.path ?? "")" } }

    /// Words written on a new page, which is then left. Answers the note's id, which the app makes.
    @discardableResult private func write(_ store: NoteListStore, _ words: String) async -> String {
        let page = store.newPage()
        page.type(words)
        await store.left(page)
        return page.id
    }

    // Break: older notes scrolled to dropped each time the tab shows, so the list jumps back to its first page.
    @Test func readingAgainKeepsTheOlderNotesHere() async {
        let server = FakeServer([
            Self.list([Self.note("b"), Self.note("a")], more: true), Self.list([Self.note("old")]),
            Self.list([Self.note("new"), Self.note("b"), Self.note("a")], more: true),
        ])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(sent(server).last == "GET /v1/notes/list?before=a")
        await notes.load()
        #expect(ids(notes) == ["new", "b", "a", "old"])
    }

    // Break: a failed read of older notes leaving the spinner at the end for good; or, once the last note was deleted
    // on another phone, Try again asking for what's after it for good.
    @Test func theEndOfTheListCanAlwaysBeReadAgain() async {
        let server = FakeServer([Self.list([Self.note("b"), Self.note("a")], more: true), .offline])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(notes.moreFailed)
        server.then(.json(.notFound, #"{"error":"not_found"}"#))
        server.then(.offline)
        await notes.loadMore()
        #expect(notes.moreFailed)
        server.then(.json(.notFound, #"{"error":"not_found"}"#))
        server.then(Self.list([Self.note("b")], more: false))
        await notes.loadMore()
        #expect(!notes.moreFailed)
        #expect(ids(notes) == ["b"])
    }

    // Break: a note just written missing from the list until its save answers, or taken away again by a read sent before
    // it was saved.
    @Test func aNewNoteGoesOnTopAndStays() async {
        let before = FakeServer.Held(Self.list([Self.note("a")]))
        let server = FakeServer([Self.list([Self.note("a")]), .held(before)])
        let notes = store(server)
        await notes.load()
        let reading = Task { await notes.load() }
        await before.sent()
        let page = notes.newPage()
        page.type("Words of mine")
        let saving = FakeServer.Held(.json(.ok, Self.answer(page)))
        server.answers = [.held(saving), .offline]
        let leaving = Task { await notes.left(page) }
        await saving.sent()
        #expect(ids(notes) == [page.id, "a"])
        before.release()
        await reading.value
        saving.release()
        await leaving.value
        #expect(ids(notes) == [page.id, "a"])
        #expect(notes.unsaved.isEmpty)
    }

    // Break: a blank page left empty sent to the server, or showing as an empty row or a "Deleted".
    @Test func aPageLeftEmptyLeavesNothing() async {
        let server = FakeServer([Self.list([Self.note("a")])])
        let notes = store(server)
        await notes.load()
        await write(notes, "")
        await write(notes, " \n ")
        #expect(sent(server).count == 1)
        #expect(ids(notes) == ["a"])
        #expect(notes.message == nil)
        #expect(notes.unsaved.isEmpty)
    }

    // Spec 003, "A friend's page": Note opens a note that starts with their name. Break: one opened and left again saved as
    // a note that says only "Leo", or one with more words after the name dropped as if it were empty.
    @Test func aNoteWithOnlyTheFriendsNameItOpenedWithLeavesNothing() async {
        let server = FakeServer([Self.list([Self.note("a")])])
        let notes = store(server)
        await notes.load()
        let page = notes.newPage("Leo ")
        #expect(page.text == "Leo ")
        await page.flush()
        await notes.left(page)
        #expect(sent(server).count == 1)
        #expect(ids(notes) == ["a"])
        #expect(notes.message == nil)

        let written = notes.newPage("Leo ")
        written.type("Leo starts a new job")
        server.then(.json(.ok, Self.answer(written)))
        await notes.left(written)
        #expect(sent(server).contains("PUT /v1/notes/one/\(written.id)"))
        #expect(ids(notes) == [written.id, "a"])
    }

    // Break: an example opened and left as it was saving something made up about a real friend.
    @Test func anExampleLeftAsItWasIsNeverSaved() async {
        let server = FakeServer([Self.list([])])
        let notes = store(server)
        await notes.load()
        let page = notes.newPage("Leo wants to see the sea lions at Pier 39")
        await page.flush()
        await notes.left(page)
        #expect(sent(server).count == 1)
        #expect(notes.isFirstTime)
    }

    // Break: words typed on a new page and cleared again before it's left staying in the list and on the server.
    @Test func aNewNoteClearedAfterItSavedIsDeletedWithUndo() async {
        let server = FakeServer([Self.list([Self.note("a")])])
        let notes = store(server)
        await notes.load()
        let page = notes.newPage()
        page.type("Words of mine")
        server.then(.json(.ok, Self.answer(page)))
        await page.flush()
        page.type("")
        server.then(.json(.noContent, ""))
        await notes.left(page)
        #expect(sent(server).last == "DELETE /v1/notes/one/\(page.id)")
        #expect(ids(notes) == ["a"])
        #expect(notes.message?.kind == .deleted(page.id))
    }

    // Break: the crisis screen lost because the page closed before its save answered.
    @Test func theCrisisScreenShowsForANoteLeftBeforeItsSaveAnswers() async {
        let server = FakeServer([Self.list([])])
        let notes = store(server)
        await notes.load()
        let page = notes.newPage()
        page.type("I want to die")
        server.answers = [.json(.ok, Self.answer(page, crisis: true)), Self.list([])]
        await notes.left(page)
        #expect(notes.crisisShown)
        #expect(!page.crisisShown)
    }

    // Break: Nudge's own tags on a new note not showing until the app is opened again.
    @Test func aNewNoteIsReadAgainOnceNudgeHasReadIt() async {
        let server = FakeServer([Self.list([])])
        let notes = store(server)
        await notes.load()
        let page = notes.newPage()
        page.type("She got the job")
        let read = Self.list([Self.note(page.id, about: ["nova"])])
        server.answers = [.json(.ok, Self.answer(page)), Self.list([Self.note(page.id)]), read, read]
        await notes.left(page)
        await clock.waitForSleepers(1, dueWithin: .seconds(5))
        clock.advance(by: .seconds(5))
        #expect(
            await eventually {
                guard case .loaded(let list) = notes.state else { return false }
                return list.notes.first?.lines[0].tags.map(\.friendId) == ["nova"]
            })
    }

    // Break: the app closed from a note's page, then opened with no connection, showing the list without that note:
    // offline it shows the list as it was last read (specs/020-offline, "Opening").
    @Test func theListIsReadAgainWhileANoteStaysOpen() async {
        let server = FakeServer([Self.list([])])
        let notes = store(server)
        await notes.load()
        let page = notes.newPage()
        page.type("She got the job")
        server.then(.json(.ok, Self.answer(page)))
        await clock.waitForSleepers(1, dueWithin: NotePageStore.pause)
        clock.advance(by: NotePageStore.pause)
        await clock.waitForSleepers(1, dueWithin: NotePageStore.rereads[0])
        server.then(.json(.ok, Self.note(page.id)))
        server.then(Self.list([Self.note(page.id)]))
        clock.advance(by: NotePageStore.rereads[0])
        #expect(await eventually { self.ids(notes) == [page.id] })
    }

    // Break: a deleted note coming back from Undo in the wrong place.
    @Test func aNotePutBackGoesWhereItWas() async throws {
        let notes = store(FakeServer([Self.list(["c", "b", "a"].map { Self.note($0) })]))
        await notes.load()
        guard case .loaded(let list) = notes.state else { return #expect(Bool(false)) }
        // The last one too, with none below it to go above.
        for note in list.notes {
            notes.remove(note.id)
            notes.put(note)
            #expect(ids(notes) == ["c", "b", "a"])
        }
    }

    // Break: a note saved before the list was first read dropping that read, so the tab spins for good.
    @Test func aNoteWrittenBeforeTheListIsReadStillReadsIt() async {
        let first = FakeServer.Held(Self.list([Self.note("a")]))
        let server = FakeServer([.held(first)])
        let notes = store(server)
        let reading = Task { await notes.load() }
        await first.sent()
        let page = notes.newPage()
        page.type("Words of mine")
        server.answers += [.json(.ok, Self.answer(page)), Self.list([Self.note(page.id), Self.note("a")])]
        await notes.left(page)
        first.release()
        await reading.value
        #expect(ids(notes) == [page.id, "a"])
    }

    // Break: a note deleted while older ones were on their way coming back with them, or one already here showing twice.
    @Test func olderNotesNeverBringBackADeletedOneOrShowOneTwice() async {
        let older = FakeServer.Held(Self.list([Self.note("c"), Self.note("d")]))
        let server = FakeServer([Self.list([Self.note("a"), Self.note("b")], more: true), .held(older)])
        let notes = store(server)
        await notes.load()
        let reading = Task { await notes.loadMore() }
        await older.sent()
        notes.remove("c")
        server.then(Self.list([Self.note("b"), Self.note("d")]))
        older.release()
        await reading.value
        #expect(ids(notes) == ["a", "b", "d"])
    }

    // Offline, then back, and a note swiped away while the list is being read. Break: "Can't reach Nudge" gone while the
    // list is still the old one, or the list never read again.
    @Test func aReadDroppedByADeleteIsReadAgain() async throws {
        let fresh = FakeServer.Held(Self.list([Self.note("a"), Self.note("new"), Self.note("b")]))
        let server = FakeServer([Self.list([Self.note("a"), Self.note("b")]), .offline, .held(fresh)])
        let line = LastUpdated()
        let notes = store(server, lastUpdated: line)
        await notes.load()
        await notes.load()
        let reading = Task { await notes.load() }
        await fresh.sent()
        let deleted = FakeServer.Held(.json(.noContent, ""))
        server.answers = [.held(deleted), Self.list([Self.note("new"), Self.note("b")])]
        let swiped = try #require(await notes.note("a"))
        let deleting = Task { await notes.delete(swiped) }
        await deleted.sent()
        fresh.release()
        await reading.value
        #expect(ids(notes) == ["b"])
        #expect(line.line(for: .notes) != nil)
        deleted.release()
        await deleting.value
        #expect(ids(notes) == ["new", "b"])
        #expect(line.line(for: .notes) == nil)
    }
}
