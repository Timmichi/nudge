import Foundation
import Testing

@testable import Nudge

/// Typing on a day's page (spec 015, "What you can do" 1; plan.md "Saving and tagging"): it saves a moment after typing
/// stops, and reads the page again a few seconds later for Nudge's tags.
@MainActor struct NotePageStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    private func store(_ server: FakeServer) -> NotePageStore {
        NotePageStore(api: api(server), day: "2026-12-21", clock: clock)
    }

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(config: config, transport: server, accessToken: { realToken })
    }

    /// The page as the server answers it: each line an (id, text, tagged friend or nil).
    private static func page(
        version: String?, _ lines: [(String, String, String?)], crisis: Bool = false, title: String = "Monday, Dec 21"
    ) -> String {
        let lines = lines.map { id, text, friend in
            let tags = friend.map { #"[{"friendId":"\#($0)","state":"auto"}]"# } ?? "[]"
            return #"{"id":"\#(id)","text":"\#(text)","writtenOn":"2026-12-21","tags":\#(tags),"unsure":[],"#
                + #""me":null,"dates":[],"known":null}"#
        }
        let version = version.map { #""\#($0)""# } ?? "null"
        return #"{"day":"2026-12-21","title":"\#(title)","version":\#(version),"#
            + #""lines":[\#(lines.joined(separator: ","))],"crisis":\#(crisis)}"#
    }

    private static let empty = page(version: nil, [])

    /// A sent body, as JSON.
    private func sent(_ body: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
    }

    private func sentLines(_ body: String) throws -> [String] {
        try #require(try sent(body)["lines"] as? [[String: String]]).compactMap { $0["text"] }
    }

    /// Lets the pause run out and waits for the save it starts to be answered.
    private func pauseEnds(_ server: FakeServer, until requests: Int) async {
        await clock.waitForSleepers(1, dueWithin: NotePageStore.pause)
        clock.advance(by: NotePageStore.pause)
        #expect(await eventually { server.requests.count >= requests })
    }

    // Break: saving on every keystroke (a request per letter), never saving, or sending the day's own title so the
    // page is renamed to its date. Plan: "The app saves a moment after typing stops".
    @Test func savesOnceAfterTypingStops() async throws {
        let server = FakeServer([.json(.ok, Self.empty)])
        let notes = store(server)
        await notes.load()
        let first = try #require(notes.lines.first).id
        notes.type("Priya got", into: first)
        await clock.waitForSleepers(1, dueWithin: NotePageStore.pause)
        notes.type("Priya got the Figma job", into: first)
        server.then(.json(.ok, Self.page(version: "v1", [(first, "Priya got the Figma job", "priya")])))
        await pauseEnds(server, until: 2)
        #expect(server.requests.count == 2)
        let body = try sent(server.bodies[1])
        #expect(body["title"] == nil)
        #expect(body["version"] == nil)
        #expect(try sentLines(server.bodies[1]) == ["Priya got the Figma job"])
        #expect(await eventually { notes.page?.lines.first?.tags.map(\.friendId) == ["priya"] })
    }

    // Break: Return keeping one line with a line break in it (the spec: "A line ends at a line break"), or the empty
    // line where the next words go being sent (the server refuses an empty line).
    @Test func returnStartsANewLine() async throws {
        let server = FakeServer([.json(.ok, Self.empty)])
        let notes = store(server)
        await notes.load()
        let first = try #require(notes.lines.first).id
        let next = notes.type("Coffee with Noah\nHe's moving", into: first)
        #expect(notes.lines.map(\.text) == ["Coffee with Noah", "He's moving", ""])
        #expect(next == notes.lines[1].id)
        // Return at the end of the last line goes to the empty line under it, never a second empty one.
        #expect(notes.type("He's moving\n", into: notes.lines[1].id) == notes.lines[2].id)
        #expect(notes.lines.map(\.text) == ["Coffee with Noah", "He's moving", ""])
        server.then(.json(.ok, Self.page(version: "v1", [])))
        await pauseEnds(server, until: 2)
        #expect(try sentLines(server.bodies[1]) == ["Coffee with Noah", "He's moving"])
    }

    // Break: never reading the page again, so a tag from Nudge's reading call only shows after leaving the page, or a
    // reread putting back old words over what was typed since. Plan: "reads the page again a few seconds later".
    @Test func readsAgainAfterASaveForNudgesTags() async throws {
        let server = FakeServer([.json(.ok, Self.empty)])
        let notes = store(server)
        await notes.load()
        let id = try #require(notes.lines.first).id
        notes.type("She's been vegetarian since last year", into: id)
        server.then(.json(.ok, Self.page(version: "v1", [(id, "She's been vegetarian since last year", nil)])))
        await pauseEnds(server, until: 2)
        server.then(.json(.ok, Self.page(version: "v1", [(id, "She's been vegetarian since last year", "priya")])))
        await clock.waitForSleepers(1, dueWithin: NotePageStore.rereads[0])
        clock.advance(by: NotePageStore.rereads[0])
        #expect(await eventually { notes.page?.lines.first?.tags.map(\.friendId) == ["priya"] })
        #expect(server.requests[2].method == .get)
        #expect(notes.lines.first?.text == "She's been vegetarian since last year")
    }

    // Break: a 409 changed losing what was typed here, dropping the line the chat saved meanwhile, or saving again on
    // the old version forever. Plan: "409 changed (another phone saved since `version`)".
    @Test func aSaveFromElsewhereKeepsBothPagesLines() async throws {
        let server = FakeServer([.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)]))])
        let notes = store(server)
        await notes.load()
        notes.type("Noah is sick, flu", into: "a")
        server.answers += [
            .json(.conflict, #"{"error":"changed"}"#),
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil), ("b", "Sam's moving to Denver", nil)])),
            .json(
                .ok, Self.page(version: "v3", [("a", "Noah is sick, flu", nil), ("b", "Sam's moving to Denver", nil)])),
        ]
        await pauseEnds(server, until: 4)
        #expect(try sent(server.bodies[3])["version"] as? String == "v2")
        #expect(try sentLines(server.bodies[3]) == ["Noah is sick, flu", "Sam's moving to Denver"])
        #expect(await eventually { notes.problem == nil && notes.page?.version == "v3" })
    }

    // Break: the merge after a 409 keeping this phone's copy of every line, so a line another phone changed goes back
    // to its old words and one it deleted comes back, or a line saved there going to the bottom instead of after the
    // line it follows there. Plan: "409 changed (another phone saved since `version`)".
    @Test func aSaveFromElsewhereKeepsItsChangesAndDeletions() async throws {
        let server = FakeServer([
            .json(
                .ok,
                Self.page(
                    version: "v1",
                    [("a", "Noah is sick", nil), ("b", "Sam's moving", nil), ("c", "Coffee Friday", nil)]))
        ])
        let notes = store(server)
        await notes.load()
        notes.type("Noah is sick, flu", into: "a")
        let there: [(String, String, String?)] = [
            ("a", "Noah is sick", nil), ("n", "Lunch with Priya", nil), ("b", "Sam's moving to Denver", nil),
        ]
        server.answers += [
            .json(.conflict, #"{"error":"changed"}"#), .json(.ok, Self.page(version: "v2", there)),
            .json(.ok, Self.page(version: "v3", [])),
        ]
        await pauseEnds(server, until: 4)
        #expect(try sentLines(server.bodies[3]) == ["Noah is sick, flu", "Lunch with Priya", "Sam's moving to Denver"])
    }

    // Break: Restore not reaching the server, or losing the restored lines or what was typed. Spec item 9: "Today's
    // note is in Recently deleted. Restore it to add to it." with Restore.
    @Test func restoringADeletedPageKeepsWhatWasTyped() async throws {
        let server = FakeServer([.json(.ok, Self.empty), .json(.conflict, #"{"error":"in_recently_deleted"}"#)])
        let notes = store(server)
        await notes.load()
        let id = try #require(notes.lines.first).id
        notes.type("Noah is back from Denver", into: id)
        await pauseEnds(server, until: 2)
        #expect(await eventually { notes.problem == .inRecentlyDeleted })
        server.answers += [
            .json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)])),
            .json(.ok, Self.page(version: "v2", [(id, "Noah is back from Denver", nil), ("a", "Noah is sick", nil)])),
        ]
        await notes.restore()
        #expect(server.requests[2].path?.hasSuffix("/restore") == true)
        // The restored line goes back to its place on the page, ahead of the one written since.
        #expect(try sentLines(server.bodies[3]) == ["Noah is sick", "Noah is back from Denver"])
        #expect(notes.problem == nil)
    }

    // Break: Restore dropping the page's lines when this phone had shown them before the page was deleted elsewhere,
    // since they look like lines deleted here. Spec item 9: Restore brings the note back.
    @Test func restoringBringsBackLinesThisPhoneHadShown() async throws {
        let server = FakeServer([.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)]))])
        let notes = store(server)
        await notes.load()
        // Deleted on another phone: the page reads empty here.
        server.then(.json(.ok, Self.empty))
        await notes.load()
        let id = try #require(notes.lines.last).id
        notes.type("Coffee Friday", into: id)
        server.then(.json(.conflict, #"{"error":"in_recently_deleted"}"#))
        await notes.flush()
        #expect(notes.problem == .inRecentlyDeleted)
        server.answers += [
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil)])),
            .json(.ok, Self.page(version: "v3", [("a", "Noah is sick", nil), (id, "Coffee Friday", nil)])),
        ]
        await notes.restore()
        #expect(try sentLines(server.bodies[4]) == ["Noah is sick", "Coffee Friday"])
    }

    // Break: Restore bringing back a line deleted here before the save found the page in Recently deleted.
    @Test func restoringKeepsALineDeletedHere() async throws {
        let server = FakeServer([
            .json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil), ("b", "Coffee Friday", nil)]))
        ])
        let notes = store(server)
        await notes.load()
        notes.type("", into: "b")
        notes.leave("b")
        notes.type("Noah is sick, flu", into: "a")
        server.then(.json(.conflict, #"{"error":"in_recently_deleted"}"#))
        await notes.flush()
        server.answers += [
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil), ("b", "Coffee Friday", nil)])),
            .json(.ok, Self.page(version: "v3", [("a", "Noah is sick, flu", nil)])),
        ]
        await notes.restore()
        #expect(try sentLines(server.bodies[3]) == ["Noah is sick, flu"])
    }

    // Break: a second tap on Restore while the first is out sending it twice, so what was typed is merged and saved
    // twice.
    @Test func restoreTappedTwiceSendsOnce() async throws {
        let server = FakeServer([.json(.ok, Self.empty), .json(.conflict, #"{"error":"in_recently_deleted"}"#)])
        let notes = store(server)
        await notes.load()
        notes.type("Noah is back from Denver", into: try #require(notes.lines.first).id)
        await notes.flush()
        let slow = FakeServer.Held(.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)])))
        server.answers += [.held(slow), .json(.ok, Self.page(version: "v2", [])), .json(.ok, Self.empty)]
        let first = Task { await notes.restore() }
        await slow.sent()
        await notes.restore()
        slow.release()
        await first.value
        #expect(server.requests.filter { $0.path?.hasSuffix("/restore") == true }.count == 1)
    }

    // Break: a page renamed on another phone getting its old title back from this phone's next save, when the title
    // here was never touched. Plan: "409 changed (another phone saved since `version`)".
    @Test func aSaveFromElsewhereKeepsItsTitle() async throws {
        let server = FakeServer([.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)]))])
        let notes = store(server)
        await notes.load()
        notes.type("Noah is sick, flu", into: "a")
        server.answers += [
            .json(.conflict, #"{"error":"changed"}"#),
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil)], title: "Noah's week")),
            .json(.ok, Self.page(version: "v3", [("a", "Noah is sick, flu", nil)], title: "Noah's week")),
        ]
        await notes.flush()
        #expect(try sent(server.bodies[3])["title"] as? String == "Noah's week")
        #expect(notes.title == "Noah's week")
    }

    // Break: a full page or crisis words passing silently. Spec item 7: "Today's note is full. Delete some lines to add
    // more."; the crisis card shows once when a save says so.
    @Test func aFullPageSaysSoAndCrisisWordsShowTheCrisisScreen() async throws {
        let server = FakeServer([.json(.ok, Self.empty), .json(.conflict, #"{"error":"note_full"}"#)])
        let notes = store(server)
        await notes.load()
        let id = try #require(notes.lines.first).id
        notes.type("A long day", into: id)
        await pauseEnds(server, until: 2)
        #expect(await eventually { notes.problem == .full })
        server.then(.json(.ok, Self.page(version: "v1", [(id, "A hard day", nil)], crisis: true)))
        notes.type("A hard day", into: id)
        await pauseEnds(server, until: 3)
        #expect(await eventually { notes.crisisShown && notes.problem == nil })
    }

    // Break: a reread that started before a save landing after its answer, so the page shows the words from before
    // the save (and the next save starts from an old version). Plan: "reads the page again a few seconds later".
    @Test func aSlowReadNeverLandsOverANewerSave() async throws {
        let server = FakeServer([.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)]))])
        let notes = store(server)
        await notes.load()
        let slow = FakeServer.Held(.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)])))
        server.then(.held(slow))
        let reading = Task { await notes.load() }
        await slow.sent()
        notes.type("Noah is sick, flu", into: "a")
        server.then(.json(.ok, Self.page(version: "v2", [("a", "Noah is sick, flu", nil)])))
        await notes.flush()
        slow.release()
        await reading.value
        #expect(notes.lines.first?.text == "Noah is sick, flu")
        #expect(notes.page?.version == "v2")
    }

    // Break: the keyboard left on the first piece of a long paste the server cut into lines (2,000 characters each),
    // so the next words go into the middle of the paste instead of after it.
    @Test func aLongPasteKeepsTheKeyboardAtItsEnd() async throws {
        let server = FakeServer([.json(.ok, Self.empty)])
        let notes = store(server)
        await notes.load()
        let id = try #require(notes.lines.first).id
        let first = String(repeating: "a", count: 2000)
        notes.type(first + "bbb", into: id)
        server.then(.json(.ok, Self.page(version: "v1", [(id, first, nil), ("rest", "bbb", nil)])))
        await pauseEnds(server, until: 2)
        #expect(await eventually { notes.lines.map(\.id).prefix(2) == [id, "rest"] })
        #expect(notes.moved == .init(from: id, to: "rest"))
    }

    // Break: a save that fails on the way out of the page going with the page, so the words are lost and nothing
    // says so, or the Notes list not read again for what was saved. Plan: "saved on leaving the page".
    @Test func aPageLeftUnsavedStaysOnTheList() async throws {
        let server = FakeServer([.json(.ok, Self.empty)])
        let notes = store(server)
        let list = NotesStore(api: api(server))
        await notes.load()
        let id = try #require(notes.lines.first).id
        notes.type("Noah is back from Denver", into: id)
        await notes.flush()
        #expect(notes.problem == .couldntSave)
        // Leaving tries once more, offline again.
        server.answers += [.offline, .json(.ok, #"{"days":[],"more":false}"#)]
        await list.left(notes)
        #expect(server.requests.last?.path?.hasPrefix("/v1/notes") == true)
        #expect(list.unsaved.map(\.day) == ["2026-12-21"])
        #expect(list.page("2026-12-21").lines.first?.text == "Noah is back from Denver")
        // Opened again and saved: the list lets it go.
        server.answers += [
            .json(.ok, Self.page(version: "v1", [(id, "Noah is back from Denver", nil)])),
            .json(.ok, #"{"days":[],"more":false}"#),
        ]
        await list.page("2026-12-21").save()
        await list.left(notes)
        #expect(list.unsaved.isEmpty)
    }

    // Break: the crisis screen coming back at every pause while a line with words about self-harm is typed, since the
    // server answers crisis for each changed line. Plan: "the crisis card shows once".
    @Test func theCrisisScreenShowsOnceForALine() async throws {
        let server = FakeServer([.json(.ok, Self.empty)])
        let notes = store(server)
        await notes.load()
        let id = try #require(notes.lines.first).id
        notes.type("A hard day", into: id)
        server.then(.json(.ok, Self.page(version: "v1", [(id, "A hard day", nil)], crisis: true)))
        await notes.flush()
        #expect(notes.crisisShown)
        notes.crisisShown = false
        notes.type("A hard day, still", into: id)
        server.then(.json(.ok, Self.page(version: "v2", [(id, "A hard day, still", nil)], crisis: true)))
        await notes.flush()
        #expect(!notes.crisisShown)
    }

    // Break: the title cut at 100 characters rather than the server's 100 UTF-16 units, so a title of emoji is refused
    // and the page never saves again.
    @Test func aTitleFitsTheServersLimit() {
        let notes = store(FakeServer([]))
        notes.rename(String(repeating: "🎉", count: 60))
        #expect(notes.title.utf16.count <= 100)
        #expect(notes.title.hasPrefix("🎉🎉"))
    }

    // Break: a second day that couldn't save replacing the first on the list, so the first day's words are gone.
    @Test func everyDayLeftUnsavedIsKept() async throws {
        let server = FakeServer([])
        let list = NotesStore(api: api(server))
        let days = ["2026-12-20", "2026-12-21"].map { NotePageStore(api: api(server), day: $0, clock: clock) }
        // Offline, each one's save fails: both stay.
        for page in days {
            server.answers += [.json(.ok, Self.empty)]
            await page.load()
            page.type("Noah", into: try #require(page.lines.first).id)
            await list.left(page)
        }
        #expect(list.unsaved.map(\.day) == ["2026-12-21", "2026-12-20"])
        #expect(list.page("2026-12-20") === days[0])
    }
}
