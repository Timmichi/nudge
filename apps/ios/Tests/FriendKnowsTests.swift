import Foundation
import Testing

@testable import Nudge

/// What Nudge knows on a friend's page (spec 015, "What Nudge knows"): facts with the note and day they came from,
/// patterns from the last 90 days, and × taking one away for good.
@MainActor struct FriendKnowsTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ server: FakeServer) -> FriendKnowsStore {
        FriendKnowsStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), friendId: "noah")
    }

    /// GET /v1/friends/noah/notes, with one fact, one pattern and one line.
    private static func knows(facts: Bool = true, patterns: Bool = true) -> FakeServer.Answer {
        let fact = facts ? #"{"lineId":"l1","day":"2026-11-24","text":"Noah's sister is Lena"}"# : ""
        let pattern = patterns ? #"{"key":"mostly:text","text":"You mostly text Noah"}"# : ""
        return .json(
            .ok,
            #"{"lines":[{"id":"l1","text":"His sister Lena visits in December","writtenOn":"2026-11-24","tags":[],"#
                + #""unsure":[],"me":null,"known":"nudge","dates":[],"day":"2026-11-24"}],"more":false,"#
                + #""knows":{"facts":[\#(fact)],"patterns":[\#(pattern)],"replaced":[]}}"#)
    }

    // Break: a fact shown without the note it came from, or with the wrong day (Tim asked to see where each came from,
    // spec 015: "Priya is vegetarian · from your note, Dec 20"); or a pattern offered a line to open.
    @Test func factsSayWhichNoteTheyCameFrom() async throws {
        let knows = store(FakeServer([Self.knows()]))
        await knows.load()
        #expect(knows.items.map(\.text) == ["Noah's sister is Lena", "You mostly text Noah"])
        #expect(knows.items.map(\.source) == ["From your note, Tue Nov 24", "From your last 90 days"])
        try #require(knows.items.count == 2)
        #expect(knows.fact(knows.items[0].id) == .init(lineId: "l1", day: "2026-11-24", text: "Noah's sister is Lena"))
        #expect(knows.fact(knows.items[1].id) == nil)
    }

    // Break: × on a fact sent as a pattern (or the other way round), so it comes back; or sent to the wrong line.
    @Test func eachRemovalGoesToItsOwnRoute() async throws {
        let server = FakeServer([
            Self.knows(), .json(.ok, #"{"day":"2026-11-24","title":"","version":"v1","lines":[]}"#),
            Self.knows(facts: false), .json(.noContent, ""), Self.knows(facts: false, patterns: false),
        ])
        let knows = store(server)
        await knows.load()
        await knows.remove(try #require(knows.items.first).id)
        await knows.remove(try #require(knows.items.first).id)
        let changes = zip(server.requests, server.bodies).filter { $0.0.method != .get }
        #expect(
            changes.map { "\($0.0.method) \($0.0.path ?? "")" } == [
                "PATCH /v1/notes/lines/l1", "DELETE /v1/friends/noah/patterns/mostly%3Atext",
            ])
        let sent =
            try JSONSerialization.jsonObject(with: Data(try #require(changes.first?.1).utf8)) as? [String: String]
        #expect(sent == ["known": "removed"])
        #expect(knows.items.isEmpty)
    }

    // Break: a fact removed for good coming back on the card, with no word why, when the read after it fails.
    @Test func aRemovedFactStaysGoneWhenTheNextReadFails() async throws {
        let server = FakeServer([
            Self.knows(), .json(.ok, #"{"day":"2026-11-24","title":"","version":"v1","lines":[]}"#), .offline,
        ])
        let knows = store(server)
        await knows.load()
        await knows.remove(try #require(knows.items.first).id)
        #expect(knows.items.map(\.text) == ["You mostly text Noah"])
        #expect(knows.problem == nil)
    }

    // Break: a removal that didn't get through left off the card, so it looks gone but Nudge still uses it.
    @Test func aRemovalThatFailsComesBackWithALine() async throws {
        let knows = store(FakeServer([Self.knows(), .offline]))
        await knows.load()
        await knows.remove(try #require(knows.items.last).id)
        #expect(knows.items.count == 2)
        #expect(knows.problem == "Couldn't remove that. Try again.")
    }
}
