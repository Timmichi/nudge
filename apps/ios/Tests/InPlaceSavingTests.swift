import Foundation
import Testing

@testable import Nudge

/// Edit in place on Today (specs/013-edit-in-place): a change saved after its sheet closed. Only the network and the
/// clock are fake.
@MainActor struct InPlaceSavingTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    private static let promise =
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
        + #""stars":80,"day":"2026-12-08","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
        + #""firstDay":"2026-12-07","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"#
        + #""friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}],"friend":null}"#
    private static let today = FakeServer.Answer.json(
        .ok,
        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":[\#(promise)],"#
            + #""friends":[],"done":0,"total":1}]}"#)
    private static let changed = FakeServer.Answer.json(.ok, #"{"bubble":\#(promise),"changeId":null}"#)

    // Break: closing the sheet while typing losing the words, or a failure after it closed going unseen (or Try again
    // on the pill sending something else).
    @Test func closingSavesAndAFailureShowsOnTodaysPill() async throws {
        let transport = FakeServer([Self.today, .offline, .offline, .offline, Self.changed, Self.today])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        let basketball = try #require(store.board?.days.first?.open.first?.promise)
        store.sheet = .card(.edit(basketball))
        let edits = store.editing("p1", promise: true, from: .init(basketball))
        edits.typing = true
        var fields = edits.shown
        fields.details = "Bring the ball"
        edits.change(fields)
        // Swiped away while typing.
        store.sheet = nil
        // The save's two quiet retries, a second apart.
        for _ in 0..<50 where store.pill == nil {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.pill?.kind == .couldntSaveChange("Basketball"))
        await store.tryAgain()
        let patches = zip(transport.requests, transport.bodies).filter { $0.0.path == "/v1/bubbles/p1" }.map {
            try? JSONSerialization.jsonObject(with: Data($0.1.utf8)) as? [String: String]
        }
        #expect(patches == Array(repeating: ["details": "Bring the ball"], count: 4))
        #expect(store.pill == nil)
        #expect(store.inPlace["p1"] == nil, "Saved and closed, nothing is left waiting")
    }
}
