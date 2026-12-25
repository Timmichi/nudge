import Foundation
import Testing

@testable import Nudge

/// What Nudge knows on a friend's page (spec 015, "What Nudge knows" and "A line Nudge won't use").
@MainActor struct FriendKnowsTests {
    private func store(_ server: FakeServer) -> FriendKnowsStore {
        FriendKnowsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), friendId: "noah")
    }

    private static let lena = #"{"lineId":"l1","day":"2026-11-24","text":"Noah's sister is Lena","by":"nudge"}"#
    private static let dry = #"{"lineId":"l2","day":"2026-11-19","text":"Noah doesn't drink","by":"you"}"#

    /// GET /v1/friends/noah/notes with these facts and one pattern.
    private static func knows(_ facts: String...) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"lines":[],"more":false,"knows":{"facts":[\#(facts.joined(separator: ","))],"#
                + #""patterns":[{"key":"mostly:text","text":"You mostly text Noah"}],"replaced":[]}}"#)
    }

    private static let marked = FakeServer.Answer.json(
        .ok, #"{"day":"2026-11-24","title":"","version":"v1","lines":[]}"#)

    // Break: a fact shown without its note's day, or one you added shown as Nudge's (Tim asked to see where each came
    // from; board "What Nudge knows").
    @Test func eachSaysWhereItCameFrom() async {
        let knows = store(FakeServer([Self.knows(Self.lena, Self.dry)]))
        await knows.load()
        #expect(knows.items.map(\.text) == ["Noah's sister is Lena", "Noah doesn't drink", "You mostly text Noah"])
        #expect(
            knows.items.map(\.source) == [
                "From your note, Tue Nov 24", "Added by you · from your note, Thu Nov 19", "From your last 90 days",
            ])
    }

    // Break: a pattern's × sent as a line's, so it comes back; or the pill for a line in your note shown for a pattern,
    // which has none.
    @Test func aPatternGoesForGoodWithNoPill() async {
        let server = FakeServer([Self.knows(Self.lena), .json(.noContent, "")])
        let knows = store(server)
        await knows.load()
        await knows.remove("mostly:text")
        #expect(knows.items.map(\.id) == ["l1"])
        #expect(knows.wontUse.pill == nil)
        #expect(knows.problem == nil)
        #expect(server.requests.last?.method == .delete)
        #expect(server.requests.last?.path == "/v1/friends/noah/patterns/mostly%3Atext")
    }

    // Break: a pattern the server still has left off the card, so it looks gone but Nudge goes on using it.
    @Test func aPatternThatCouldntBeRemovedComesBack() async {
        let knows = store(FakeServer([Self.knows(Self.lena), .offline]))
        await knows.load()
        await knows.remove("mostly:text")
        #expect(knows.items.map(\.id) == ["l1", "mostly:text"])
        #expect(knows.problem == "Couldn't remove that. Check your connection, then try again.")
    }

    // Break: "Couldn't remove that" from a fact still under the card after a pattern's × got through.
    @Test func aLaterRemovalClearsTheProblem() async {
        let knows = store(FakeServer([Self.knows(Self.lena), .offline, .json(.noContent, "")]))
        await knows.load()
        await knows.remove("l1")
        #expect(knows.problem == "Couldn't remove that. Check your connection, then try again.")
        await knows.remove("mostly:text")
        #expect(knows.items.map(\.id) == ["l1"])
        #expect(knows.problem == nil)
    }

    // Break: an empty page with no word why when the card can't be read, or the words staying once it can.
    @Test func aFailedReadSaysSoUntilItsRead() async {
        let knows = store(FakeServer([.offline, Self.knows(Self.lena)]))
        await knows.load()
        #expect(!knows.hasLoaded)
        #expect(knows.problem == "Couldn't reach Nudge. Check your connection, then try again.")
        await knows.load()
        #expect(knows.items.count == 2)
        #expect(knows.problem == nil)
    }
}
