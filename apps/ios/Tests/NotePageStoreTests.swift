import Foundation
import Testing

@testable import Nudge

/// Typing on a note's own page (spec 015, "One running list"; plan.md "Saving and tagging"): it saves a moment after
/// typing stops, and reads the note again a few seconds later for Nudge's tags.
@MainActor struct NotePageStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    /// A new note, or one the server has with these lines, each an (id, text).
    private func store(_ server: FakeServer, _ lines: [(String, String)] = []) -> NotePageStore {
        let lines = lines.map { id, text in
            NotePage.Line(id: id, text: text, writtenOn: "2026-12-21", tags: [], unsure: [], me: nil, dates: [])
        }
        return NotePageStore(
            api: api(server),
            note: Note(id: "n", day: "2026-12-21", version: lines.isEmpty ? nil : "v1", lines: lines), clock: clock)
    }

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(config: config, transport: server, accessToken: { realToken })
    }

    /// The page as the server answers it: each line an (id, text, tagged friend or nil).
    private static func page(
        version: String?, _ lines: [(String, String, String?)], crisis: Bool = false
    ) -> String {
        let lines = lines.map { id, text, friend in
            let tags = friend.map { #"[{"friendId":"\#($0)","state":"auto"}]"# } ?? "[]"
            return #"{"id":"\#(id)","text":"\#(text)","writtenOn":"2026-12-21","tags":\#(tags),"unsure":[],"#
                + #""me":null,"dates":[],"known":null}"#
        }
        let version = version.map { #""\#($0)""# } ?? "null"
        return #"{"id":"n","day":"2026-12-21","version":\#(version),"#
            + #""lines":[\#(lines.joined(separator: ","))],"crisis":\#(crisis)}"#
    }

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

    // Break: saving on every keystroke (a request per letter), or never saving. Plan: "The app saves a moment after
    // typing stops".
    @Test func savesOnceAfterTypingStops() async throws {
        let server = FakeServer([])
        let notes = store(server)
        let first = notes.lines[0].id
        notes.type("Priya got")
        await clock.waitForSleepers(1, dueWithin: NotePageStore.pause)
        notes.type("Priya got the Figma job")
        server.then(.json(.ok, Self.page(version: "v1", [(first, "Priya got the Figma job", "priya")])))
        await pauseEnds(server, until: 1)
        #expect(server.requests.count == 1)
        let body = try sent(server.bodies[0])
        #expect(body["version"] == nil)
        #expect(try sentLines(server.bodies[0]) == ["Priya got the Figma job"])
        #expect(await eventually { notes.page.lines.first?.tags.map(\.friendId) == ["priya"] })
    }

    // Break: Return keeping one line with a line break in it (the spec: "A line ends at a line break"), an empty line
    // sent (the server refuses one), or the answer taking the empty line being written on away.
    @Test func eachRowWithWordsIsALine() async throws {
        let server = FakeServer([])
        let notes = store(server)
        let typed = "Coffee with Noah\n\nHe's moving\n"
        notes.type(typed)
        let ids = notes.lines.map(\.id)
        server.then(
            .json(.ok, Self.page(version: "v1", [(ids[0], "Coffee with Noah", nil), (ids[2], "He's moving", nil)])))
        await notes.flush()
        #expect(try sentLines(server.bodies[0]) == ["Coffee with Noah", "He's moving"])
        #expect(notes.text == typed)
        #expect(notes.lines.map(\.id) == ids)
    }

    // Break: "Saved" shown before the server has the words, while newer ones wait, or on a note only opened to read.
    // Spec: "Saved" shows by the day once the words are on the server, never before.
    @Test func savedShowsOnlyOnceTheServerHasEveryWord() async throws {
        let saving = FakeServer.Held(.json(.ok, Self.page(version: "v2", [("a", "Noah is sick, flu", nil)])))
        let server = FakeServer([.held(saving)])
        let notes = store(server, [("a", "Noah is sick")])
        #expect(!notes.isSaved)
        notes.type("Noah is sick, flu")
        let flushing = Task { await notes.flush() }
        await saving.sent()
        #expect(!notes.isSaved)
        saving.release()
        await flushing.value
        #expect(notes.isSaved)
        notes.type("Noah is sick, flu. Call him")
        #expect(!notes.isSaved)
        await notes.flush()
        #expect(notes.problem == .couldntSave)
        #expect(!notes.isSaved)
    }

    // Break: a line deleted here before its save's answer came back, read later as one another phone wrote, so it's
    // back on the page.
    @Test func aLineDeletedWhileItsSaveIsOutStaysDeleted() async throws {
        let server = FakeServer([.offline])
        let notes = store(server)
        notes.type("Noah is back\nSam moved")
        let ids = notes.lines.map(\.id)
        await notes.flush()
        notes.type("Noah is back")
        // That save did get through: only its answer was lost.
        let there = Self.page(version: "v1", [(ids[0], "Noah is back", nil), (ids[1], "Sam moved", nil)])
        server.answers = [
            .json(.conflict, #"{"error":"changed"}"#), .json(.ok, there), .json(.ok, there),
            .json(.ok, Self.page(version: "v2", [(ids[0], "Noah is back", nil)])),
        ]
        await notes.flush()
        #expect(try sentLines(try #require(server.bodies.last)) == ["Noah is back"])
        #expect(notes.text == "Noah is back")
    }

    // Break: a long paste whose save's answer was lost, which the server had cut in pieces, saved a second time beside
    // them.
    @Test func aLongPasteIsNeverDoubledAfterALostAnswer() async throws {
        let server = FakeServer([.offline])
        let notes = store(server)
        let start = String(repeating: "a", count: 2000)
        notes.type(start + "bbb")
        let id = notes.lines[0].id
        await notes.flush()
        let there = Self.page(version: "v1", [(id, start, nil), ("rest", "bbb", nil)])
        server.answers = [
            .json(.conflict, #"{"error":"changed"}"#), .json(.ok, there), .json(.ok, there), .json(.ok, there),
        ]
        await notes.flush()
        #expect(try sentLines(try #require(server.bodies.last)) == [start, "bbb"])
        #expect(notes.problem == nil)
    }

    // Break: never reading the page again, so a tag from Nudge's reading call only shows after leaving the page, or a
    // reread putting back old words over what was typed since. Plan: "reads the page again a few seconds later".
    @Test func readsAgainAfterASaveForNudgesTags() async throws {
        let server = FakeServer([])
        let notes = store(server)
        let id = notes.lines[0].id
        notes.type("She's been vegetarian since last year")
        server.then(.json(.ok, Self.page(version: "v1", [(id, "She's been vegetarian since last year", nil)])))
        await pauseEnds(server, until: 1)
        server.then(.json(.ok, Self.page(version: "v1", [(id, "She's been vegetarian since last year", "priya")])))
        await clock.waitForSleepers(1, dueWithin: NotePageStore.rereads[0])
        clock.advance(by: NotePageStore.rereads[0])
        #expect(await eventually { notes.page.lines.first?.tags.map(\.friendId) == ["priya"] })
        #expect(server.requests[1].method == .get)
        #expect(notes.lines.first?.text == "She's been vegetarian since last year")
    }

    // Break: a 409 changed losing what was typed here, dropping the line the chat saved meanwhile, or saving again on
    // the old version forever. Plan: "409 changed (another phone saved since `version`)".
    @Test func aSaveFromElsewhereKeepsBothPagesLines() async throws {
        let server = FakeServer([])
        let notes = store(server, [("a", "Noah is sick")])
        notes.type("Noah is sick, flu")
        server.answers += [
            .json(.conflict, #"{"error":"changed"}"#),
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil), ("b", "Sam's moving to Denver", nil)])),
            .json(
                .ok, Self.page(version: "v3", [("a", "Noah is sick, flu", nil), ("b", "Sam's moving to Denver", nil)])),
        ]
        await pauseEnds(server, until: 3)
        #expect(try sent(server.bodies[2])["version"] as? String == "v2")
        #expect(try sentLines(server.bodies[2]) == ["Noah is sick, flu", "Sam's moving to Denver"])
        #expect(await eventually { notes.problem == nil && notes.page.version == "v3" })
    }

    // Break: the merge after a 409 keeping this phone's copy of every line, so a line another phone changed goes back
    // to its old words and one it deleted comes back, or a line saved there going to the bottom instead of after the
    // line it follows there. Plan: "409 changed (another phone saved since `version`)".
    @Test func aSaveFromElsewhereKeepsItsChangesAndDeletions() async throws {
        let server = FakeServer([])
        let notes = store(server, [("a", "Noah is sick"), ("b", "Sam's moving"), ("c", "Coffee Friday")])
        #expect(notes.text == "Noah is sick\n\nSam's moving\n\nCoffee Friday")
        notes.type("Noah is sick, flu\n\nSam's moving\n\nCoffee Friday")
        let there: [(String, String, String?)] = [
            ("a", "Noah is sick", nil), ("n", "Lunch with Priya", nil), ("b", "Sam's moving to Denver", nil),
        ]
        server.answers += [
            .json(.conflict, #"{"error":"changed"}"#), .json(.ok, Self.page(version: "v2", there)),
            .json(.ok, Self.page(version: "v3", [])),
        ]
        await pauseEnds(server, until: 3)
        #expect(try sentLines(server.bodies[2]) == ["Noah is sick, flu", "Lunch with Priya", "Sam's moving to Denver"])
    }

    // Break: Restore not reaching the server, or losing the restored lines or what was typed. Spec item 9: "This
    // note is in Recently deleted. Restore it to add to it." with Restore.
    @Test func restoringADeletedPageKeepsWhatWasTyped() async throws {
        let server = FakeServer([.json(.conflict, #"{"error":"in_recently_deleted"}"#)])
        let notes = store(server)
        let id = notes.lines[0].id
        notes.type("Noah is back from Denver")
        await pauseEnds(server, until: 1)
        #expect(await eventually { notes.problem == .inRecentlyDeleted })
        server.answers += [
            .json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)])),
            .json(.ok, Self.page(version: "v2", [(id, "Noah is back from Denver", nil), ("a", "Noah is sick", nil)])),
        ]
        await notes.restore()
        #expect(server.requests[1].path?.hasSuffix("/restore") == true)
        // The restored line goes back to its place on the page, ahead of the one written since.
        #expect(try sentLines(server.bodies[2]) == ["Noah is sick", "Noah is back from Denver"])
        #expect(notes.problem == nil)
    }

    // Break: Restore dropping the page's lines when this phone had shown them before the page was deleted elsewhere,
    // since they look like lines deleted here. Spec item 9: Restore brings the note back.
    @Test func restoringBringsBackLinesThisPhoneHadShown() async throws {
        // Deleted on another phone: the page reads empty here.
        let server = FakeServer([.json(.ok, Self.page(version: nil, []))])
        let notes = store(server, [("a", "Noah is sick")])
        await notes.load()
        let id = notes.lines[0].id
        notes.type("Coffee Friday")
        server.then(.json(.conflict, #"{"error":"in_recently_deleted"}"#))
        await notes.flush()
        #expect(notes.problem == .inRecentlyDeleted)
        server.answers += [
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil)])),
            .json(.ok, Self.page(version: "v3", [("a", "Noah is sick", nil), (id, "Coffee Friday", nil)])),
        ]
        await notes.restore()
        #expect(try sentLines(server.bodies[3]) == ["Noah is sick", "Coffee Friday"])
    }

    // Break: Restore bringing back a line deleted here before the save found the page in Recently deleted.
    @Test func restoringKeepsALineDeletedHere() async throws {
        let server = FakeServer([.json(.conflict, #"{"error":"in_recently_deleted"}"#)])
        let notes = store(server, [("a", "Noah is sick"), ("b", "Coffee Friday")])
        notes.type("Noah is sick, flu")
        await notes.flush()
        server.answers += [
            .json(.ok, Self.page(version: "v2", [("a", "Noah is sick", nil), ("b", "Coffee Friday", nil)])),
            .json(.ok, Self.page(version: "v3", [("a", "Noah is sick, flu", nil)])),
        ]
        await notes.restore()
        #expect(try sentLines(server.bodies[2]) == ["Noah is sick, flu"])
    }

    // Break: a second tap on Restore while the first is out sending it twice, so what was typed is merged and saved
    // twice.
    @Test func restoreTappedTwiceSendsOnce() async throws {
        let server = FakeServer([.json(.conflict, #"{"error":"in_recently_deleted"}"#)])
        let notes = store(server)
        notes.type("Noah is back from Denver")
        await notes.flush()
        let slow = FakeServer.Held(.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)])))
        server.answers += [.held(slow), .json(.ok, Self.page(version: "v2", []))]
        let first = Task { await notes.restore() }
        await slow.sent()
        await notes.restore()
        slow.release()
        await first.value
        #expect(server.requests.filter { $0.path?.hasSuffix("/restore") == true }.count == 1)
    }

    // Break: a full page or crisis words passing silently. Spec item 7: "This note is full. Delete some lines to add
    // more."; the crisis card shows once when a save says so.
    @Test func aFullPageSaysSoAndCrisisWordsShowTheCrisisScreen() async throws {
        let server = FakeServer([.json(.conflict, #"{"error":"note_full"}"#)])
        let notes = store(server)
        let id = notes.lines[0].id
        notes.type("A long day")
        await pauseEnds(server, until: 1)
        #expect(await eventually { notes.problem == .full })
        server.then(.json(.ok, Self.page(version: "v1", [(id, "A hard day", nil)], crisis: true)))
        notes.type("A hard day")
        await pauseEnds(server, until: 2)
        #expect(await eventually { notes.crisisShown && notes.problem == nil })
    }

    // Break: a reread that started before a save landing after its answer, so the page shows the words from before
    // the save (and the next save starts from an old version). Plan: "reads the page again a few seconds later".
    @Test func aSlowReadNeverLandsOverANewerSave() async throws {
        let slow = FakeServer.Held(.json(.ok, Self.page(version: "v1", [("a", "Noah is sick", nil)])))
        let server = FakeServer([.held(slow)])
        let notes = store(server, [("a", "Noah is sick")])
        let reading = Task { await notes.load() }
        await slow.sent()
        notes.type("Noah is sick, flu")
        server.then(.json(.ok, Self.page(version: "v2", [("a", "Noah is sick, flu", nil)])))
        await notes.flush()
        slow.release()
        await reading.value
        #expect(notes.lines.first?.text == "Noah is sick, flu")
        #expect(notes.page.version == "v2")
    }

    // Break: the pieces the server cut a long paste into (2,000 characters each) sent again under new ids at the next
    // save, so they lose their tags.
    @Test func aLongPasteKeepsTheServersPieces() async throws {
        let server = FakeServer([])
        let notes = store(server)
        let id = notes.lines[0].id
        let first = String(repeating: "a", count: 2000)
        notes.type(first + "bbb")
        server.then(.json(.ok, Self.page(version: "v1", [(id, first, nil), ("rest", "bbb", nil)])))
        await notes.flush()
        notes.type(notes.text + " and more")
        #expect(notes.lines.filter { !$0.isBlank }.map(\.id) == [id, "rest"])
        #expect(notes.lines.last?.text == "bbb and more")
    }

    // Break: the crisis screen coming back at every pause while a line with words about self-harm is typed, since the
    // server answers crisis for each changed line. Plan: "the crisis card shows once".
    @Test func theCrisisScreenShowsOnceForALine() async throws {
        let server = FakeServer([])
        let notes = store(server)
        let id = notes.lines[0].id
        notes.type("A hard day")
        server.then(.json(.ok, Self.page(version: "v1", [(id, "A hard day", nil)], crisis: true)))
        await notes.flush()
        #expect(notes.crisisShown)
        notes.crisisShown = false
        notes.type("A hard day, still")
        server.then(.json(.ok, Self.page(version: "v2", [(id, "A hard day, still", nil)], crisis: true)))
        await notes.flush()
        #expect(!notes.crisisShown)
    }
}
