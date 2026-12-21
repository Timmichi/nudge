import Foundation
import Testing

@testable import Nudge

/// Typing on a day's page (spec 015, "What you can do" 1; plan.md "Saving and tagging"): it saves a moment after typing
/// stops, and reads the page again a few seconds later for Nudge's tags.
@MainActor struct NotePageStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    private func store(_ server: FakeServer) -> NotePageStore {
        NotePageStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), day: "2026-12-21",
            clock: clock)
    }

    /// The page as the server answers it: each line an (id, text, tagged friend or nil).
    private static func page(version: String?, _ lines: [(String, String, String?)], crisis: Bool = false) -> String {
        let lines = lines.map { id, text, friend in
            let tags = friend.map { #"[{"friendId":"\#($0)","state":"auto"}]"# } ?? "[]"
            return #"{"id":"\#(id)","text":"\#(text)","writtenOn":"2026-12-21","tags":\#(tags),"unsure":[],"#
                + #""me":null,"dates":[],"known":null}"#
        }
        let version = version.map { #""\#($0)""# } ?? "null"
        return #"{"day":"2026-12-21","title":"Monday, Dec 21","version":\#(version),"#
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
}
