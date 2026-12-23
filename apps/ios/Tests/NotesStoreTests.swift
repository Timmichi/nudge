import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The Notes list (spec 015, "What you can do" 1): your days with a note, newest first, 30 days a page.
@MainActor struct NotesStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ server: FakeServer) -> NotesStore {
        NotesStore(api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
    }

    /// GET /v1/notes's answer for these days.
    private static func list(_ days: [String], more: Bool) -> String {
        let days = days.map { #"{"day":"\#($0)","firstWords":"Coffee with Noah","faces":[]}"# }
        return #"{"days":[\#(days.joined(separator: ","))],"more":\#(more)}"#
    }

    private func shown(_ notes: NotesStore) -> [String] {
        guard case .loaded(let days, _) = notes.state else { return [] }
        return days.map(\.day)
    }

    // Break: a failed read of older days leaving the spinner at the end of the list for good, with nothing to tap.
    @Test func aFailedReadOfOlderDaysOffersTryAgain() async {
        let server = FakeServer([.json(.ok, Self.list(["2026-12-21", "2026-12-20"], more: true)), .offline])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(notes.moreFailed)
        #expect(shown(notes) == ["2026-12-21", "2026-12-20"])
        // Try again.
        server.then(.json(.ok, Self.list(["2026-11-30"], more: false)))
        await notes.loadMore()
        #expect(!notes.moreFailed)
        #expect(shown(notes) == ["2026-12-21", "2026-12-20", "2026-11-30"])
    }

    // Break: the read of older days thrown away because the tab was shown again meanwhile, when that read gives the
    // same list: the end of the list is the same, so nothing asks for older days again and the spinner stays.
    @Test func olderDaysStillShowAfterTheSameListIsReadAgain() async {
        let older = FakeServer.Held(.json(.ok, Self.list(["2026-11-30"], more: false)))
        let server = FakeServer([.json(.ok, Self.list(["2026-12-21", "2026-12-20"], more: true)), .held(older)])
        let notes = store(server)
        await notes.load()
        let more = Task { await notes.loadMore() }
        await older.sent()
        // The tab shows again and reads the same list.
        server.then(.json(.ok, Self.list(["2026-12-21", "2026-12-20"], more: true)))
        await notes.load()
        older.release()
        await more.value
        #expect(shown(notes) == ["2026-12-21", "2026-12-20", "2026-11-30"])
    }
}

/// What a day means on the Notes screens.
@MainActor struct NotesDayTests {
    // Break: the list taking the phone's calendar date, so at 1 AM it shows an empty "Today" for a day the server
    // hasn't started (spec: a Nudge day starts at 3 AM).
    @Test func todayStartsAt3AM() throws {
        let night = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 1)))
        let morning = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 3)))
        #expect(NotesStore.today(night) == "2026-12-21")
        #expect(NotesStore.today(morning) == "2026-12-22")
    }

    // Break: "he" read as a name because Henry and Hector start with it ("Which he?"), or a word with no friends to
    // show read as a name. Spec 015: "Sam?" when two friends share the name, "Who?" for any other word.
    @Test func whoIsForAnyWordThatIsntAName() {
        #expect(NotePageView.isName("Sam", of: ["Sam Kim", "Sam Ortiz"]))
        #expect(!NotePageView.isName("he", of: ["Henry Park", "Hector Ruiz"]))
        #expect(!NotePageView.isName("She", of: ["Shelly Tran", "Sheila Moss"]))
        #expect(!NotePageView.isName("she", of: []))
    }
}

/// Delete note (spec 015, item 9): the day's note waits 30 days in Settings → Recently deleted, with Undo on the list.
@MainActor struct NoteDeleteTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let day = "2026-12-21"

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(config: config, transport: server, accessToken: { realToken })
    }

    /// With the title a server still sends, which the app leaves alone.
    private func page(_ version: String, _ text: String) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"day":"\#(day)","title":"Monday, Dec 21","version":"\#(version)","lines":[{"id":"l1","text":"\#(text)","#
                + #""writtenOn":"\#(day)","tags":[],"unsure":[],"me":null,"dates":[],"known":null}],"crisis":false}"#)
    }

    private var list: FakeServer.Answer {
        .json(
            .ok, #"{"days":[{"day":"\#(day)","title":"Monday, Dec 21","firstWords":"Priya","faces":[]}],"more":false}"#)
    }

    private func sent(_ server: FakeServer) -> [String] {
        server.requests.map { "\($0.method) \($0.path ?? "")" }
    }

    // Break: the note deleted before the words still waiting for the pause are saved, so they're lost instead of
    // waiting in Recently deleted with the rest; or leaving the page trying to save into the deleted note, so the list
    // says "Couldn't save today's note" over the "Deleted" it should show.
    @Test func deletingSavesWhatsTypedFirstAndLeavesNothingToSave() async throws {
        let server = FakeServer([
            page("v1", "Priya got"), page("v2", "Priya got the job"), .json(.noContent, ""), list,
        ])
        let notes = NotesStore(api: api(server))
        let opened = notes.page(day)
        await opened.load()
        opened.type("Priya got the job", into: "l1")
        #expect(await opened.delete())
        await notes.left(opened)
        #expect(
            sent(server) == [
                "GET /v1/notes/\(day)", "PUT /v1/notes/\(day)", "DELETE /v1/notes/\(day)", "GET /v1/notes",
            ])
        #expect(notes.deleted?.day == day)
        #expect(notes.unsaved.isEmpty)
    }

    // Break: Delete note sent while the typed words couldn't be saved, so the note goes to Recently deleted without
    // them and Restore can't bring them back (spec 015, item 9: what's typed is saved first).
    @Test func wordsThatCouldntSaveStopTheDelete() async throws {
        let server = FakeServer([page("v1", "Priya got"), .offline, .offline])
        let opened = NotesStore(api: api(server)).page(day)
        await opened.load()
        opened.type("Priya got the job", into: "l1")
        #expect(await opened.delete() == false)
        #expect(!sent(server).contains("DELETE /v1/notes/\(day)"))
        #expect(opened.problem == .couldntSave)
        #expect(opened.lines.first?.text == "Priya got the job")
    }

    // Break: Undo on "Deleted" going nowhere, or the list not showing the note again after it comes back.
    @Test func undoBringsTheNoteBack() async throws {
        let server = FakeServer([page("v1", "Priya got the job"), .json(.noContent, ""), list, page("v1", "x"), list])
        let notes = NotesStore(api: api(server))
        let opened = notes.page(day)
        await opened.load()
        #expect(await opened.delete())
        await notes.left(opened)
        await notes.undoDelete()
        #expect(sent(server).suffix(2) == ["POST /v1/notes/\(day)/restore", "GET /v1/notes"])
        #expect(notes.deleted == nil)
    }

    // Break: a delete that didn't get through left on the list as "Couldn't save today's note", which opens a page
    // with nothing to save.
    @Test func aFailedDeleteIsSaidOnThePageOnly() async throws {
        let server = FakeServer([page("v1", "Priya got the job"), .offline, list])
        let notes = NotesStore(api: api(server))
        let opened = notes.page(day)
        await opened.load()
        #expect(await opened.delete() == false)
        #expect(opened.problem == .couldntDelete)
        await notes.left(opened)
        #expect(notes.unsaved.isEmpty)
        #expect(notes.deleted == nil)
    }

    // Break: "Couldn't restore your note" staying on Notes for good, over the "Couldn't save" a page left with unsaved
    // words would show. The note still waits in Settings → Recently deleted, so the toast goes like any other.
    @Test func aFailedUndoGoesAwayLikeAnyToast() async throws {
        let clock = ManualClock()
        let server = FakeServer([page("v1", "Priya got the job"), .json(.noContent, ""), list, .offline])
        let notes = NotesStore(api: api(server), clock: clock)
        let opened = notes.page(day)
        await opened.load()
        #expect(await opened.delete())
        await notes.left(opened)
        await notes.undoDelete()
        #expect(notes.deleted?.undoFailed == true)
        // Deleted's own window, and the failed Undo's.
        await clock.waitForSleepers(2)
        clock.advance(by: NudgeMotion.undoWindow)
        for _ in 0..<20 { await Task.yield() }
        #expect(notes.deleted == nil)
    }
}
