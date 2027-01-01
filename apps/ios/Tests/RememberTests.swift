import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Anything to remember (specs/007-hold-drop, "What you can do" 4; frame `Sheet/welcome-back · anything to
/// remember`): after a done on a Text, Call or Meet up, one optional line on today's note, tagged to every friend it
/// covered.
@MainActor struct RememberTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private static let friends = [
        TodayBoard.Friend(id: "sam", shortName: "Sam", contactId: nil),
        TodayBoard.Friend(id: "priya", shortName: "Priya", contactId: nil),
    ]

    private static func showUp(_ kind: CountsAs) -> ShowUp {
        let card = PromiseItem(
            id: "b", text: "Catch up", details: "", countsAs: kind, day: "2026-12-16", time: nil, place: nil,
            keptYourWord: true, state: "open",
            friends: friends.map { .init(id: $0.id, shortName: $0.shortName, contactId: nil, state: "open") })
        let item = TodayBoard.Item(
            id: "b", kind: .promise, label: "Promise", title: "Catch up", line: nil, stars: 20, countsAs: kind,
            friends: friends, promise: card)
        return ShowUp(item: item, answering: card)
    }

    /// Break: asking after Think of them, Pray for them, Play, Give or Help (the spec: never), or asking about Sam
    /// after a call only Priya got; or the words leaving the spec's "Anything to remember about Sam and Priya?".
    @Test func whoAndWhenItAsks() throws {
        for kind in [CountsAs.thinkOfThem, .prayForThem, .play, .give, .help] {
            #expect(RememberAsk.after(Self.showUp(kind), friendIds: nil)?.did == nil)
        }
        let call = try #require(RememberAsk.after(Self.showUp(.call), friendIds: ["priya"]))
        #expect(call.did == "You talked with Priya")
        #expect(call.question == "Anything to remember about Priya?")
        let meetUp = try #require(RememberAsk.after(Self.showUp(.meetUp), friendIds: nil))
        #expect(meetUp.question == "Anything to remember about Sam and Priya?")
        #expect(meetUp.did == "You met up with Sam and Priya")
        #expect(RememberAsk.after(Self.showUp(.text), friendIds: ["sam"])?.did == "You texted Sam")
    }

    /// Break: the line not reaching today's note tagged to both friends of a meet-up, a resend after a lost answer
    /// sending a new id (two lines), or Done with nothing typed saving an empty line (the spec: the same as Skip).
    @Test func theLineIsSavedForEveryFriendItCovered() async throws {
        let server = FakeServer([
            .offline,
            .json(
                .created, #"{"id":"x","text":"Sam's moving to Denver","day":"2026-12-16","friendIds":["sam","priya"]}"#),
        ])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }),
            clock: ManualClock(), retryPause: .zero)
        let ask = try #require(RememberAsk.after(Self.showUp(.meetUp), friendIds: nil))
        let id = UUID()
        #expect(await store.remember(ask, line: "  ", actionId: id) == .done)
        #expect(server.requests.isEmpty)
        #expect(await store.remember(ask, line: " Sam's moving to Denver\n", actionId: id) == .done)
        let sent = try #require(server.bodies.last.flatMap { $0.data(using: .utf8) })
        let body = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(body["text"] as? String == "Sam's moving to Denver")
        #expect(body["friendIds"] as? [String] == ["sam", "priya"])
        #expect(Set(server.bodies).count == 1)
        #expect(server.requests.allSatisfy { $0.path == "/v1/notes/today/lines" })
    }

    /// Today's page in Recently deleted: the server answers 409 `in_recently_deleted` and a retry fails the same way, so
    /// the sheet says what happened and what to do. Break: the plain "Couldn't save that. Try again." for it.
    @Test func aDeletedPageSaysSoAndSendsOnce() async throws {
        let server = FakeServer([.json(.conflict, #"{"error":"in_recently_deleted"}"#)])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }),
            clock: ManualClock(), retryPause: .zero)
        let ask = try #require(RememberAsk.after(Self.showUp(.call), friendIds: ["priya"]))
        let result = await store.remember(ask, line: "Priya got the job", actionId: UUID())
        #expect(result == .problem("Today's note is in Recently deleted · Restore it to add to it"))
        #expect(server.requests.count == 1)
    }

    /// Break: a line longer than the server's 500 characters being sent whole (refused, so never saved).
    @Test func aLineStopsAt500Characters() {
        #expect(RememberAsk.fitted(String(repeating: "a", count: 520)).count == 500)
        #expect(RememberAsk.fitted("short") == "short")
    }
}
