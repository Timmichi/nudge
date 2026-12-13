import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Changing a nudge's idea (specs/006-nudges, flow 4 and "The API"): rolling the dice, and saving your own words.
@MainActor struct NudgeChangeTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    /// Today with Noah's rhythm nudge, "Ask how the week went", 3 rolls left.
    private static let today = FakeServer.Answer.json(
        .ok,
        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-13","name":"Sun","bubbles":[\#(bubble)],"#
            + #""friends":[],"done":0,"total":1}]}"#)

    private static let bubble =
        #"{"id":"n1","kind":"nudge","nudgeType":"rhythm","text":"Ask how the week went","details":"","#
        + #""countsAs":"call","stars":40,"day":"2026-12-13","time":null,"state":"open","label":"Rhythm · due Fri","#
        + #""line":"This, or any catch-up by Fri","place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
        + #""makesUpForBubbleId":null,"friends":[{"id":"noah","shortName":"Noah","state":"open","doneOn":null}],"#
        + #""writtenBy":"nudge","rerollsLeft":3,"notToday":"allowed"}"#

    private static let rolled = FakeServer.Answer.json(.ok, #"{"bubble":\#(bubble),"rerollsLeft":2}"#)

    private func store(then answers: [FakeServer.Answer]) async -> (TodayStore, FakeServer) {
        let transport = FakeServer([Self.today] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        return (store, transport)
    }

    private func sent(_ transport: FakeServer, to path: String) -> [[String: AnyHashable]] {
        zip(transport.requests, transport.bodies).compactMap { request, body in
            guard request.path == path, let data = body.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: AnyHashable]
        }
    }

    // spec 7a: a resend answers the same nudge. Break: a new action id per try, so an answer lost on the way back
    // costs a second roll (and a second AI call) when the phone tries again.
    @Test func aRerollTriedAgainIsTheSameRoll() async {
        let (store, transport) = await store(then: [.offline, Self.rolled, Self.today])
        let rolling = Task { await store.reroll("n1", .makeIt(.meetUp)) }
        await clock.waitForSleepers()
        clock.advance(by: .seconds(1))
        #expect(await rolling.value == nil)
        let rolls = sent(transport, to: "/v1/bubbles/n1/reroll")
        #expect(rolls.count == 2)
        #expect(Set(rolls.map { $0["actionId"] as? String }).count == 1)
        #expect(rolls.first?["how"] as? String == "make_it")
        #expect(rolls.first?["kind"] as? String == "meet_up")
    }

    // specs/006-nudges, "When a call fails" and "The API": each no from the server in the spec's words, and the
    // roll isn't used. Break: a reason read wrongly, or a 503 (Nudge's AI down) shown as saved or as a bare error.
    @Test(arguments: [
        (409, "daily_limit", "More rerolls at 3 AM"),
        (409, "no_rerolls_left", "No rerolls left on this one"),
        (409, "not_open", "It was already answered."),
        (409, "not_rhythm", "Only a rhythm nudge can be rerolled."),
        (503, "nudge_unavailable", "Couldn't reroll · Try again"),
    ])
    func aRefusedRollSaysWhy(status: Int, error: String, words: String) async {
        let no = FakeServer.Answer.json(.init(code: status), #"{"error":"\#(error)"}"#)
        let (store, _) = await store(then: [no, Self.today])
        #expect(await store.reroll("n1", .surprise) == words)
    }

    // spec "The API": Tell Nudge sends your words, at most 300 characters. Break: the words dropped (a plain roll),
    // or a long message sent whole and refused with a 400.
    @Test func tellNudgeSendsYourWordsUpTo300() async {
        let (store, transport) = await store(then: [Self.rolled, Self.today])
        _ = await store.reroll("n1", .tell("  " + String(repeating: "a", count: 320)))
        let roll = sent(transport, to: "/v1/bubbles/n1/reroll").first
        #expect(roll?["how"] as? String == "tell")
        #expect((roll?["words"] as? String)?.count == 300)
    }

    // spec "The API": PATCH on a nudge takes text, details and countsAs. Break: sending fields that didn't change (a
    // day, which the server refuses on a rhythm nudge as rhythm_day_fixed) or losing the edit.
    @Test func savingYourWordsSendsOnlyWhatChanged() async {
        let (store, transport) = await store(then: [
            .json(.ok, #"{"bubble":\#(Self.bubble),"changeId":null}"#), Self.today,
        ])
        let before = PromiseCalls.Fields(
            text: "Ask how the week went", details: "", countsAs: .call, day: "2026-12-13", time: nil, place: "",
            friendIds: ["noah"])
        var after = before
        after.text = "Ask about the new job"
        #expect(await store.change("n1", from: before, to: after) == nil)
        let patch = sent(transport, to: "/v1/bubbles/n1").first
        #expect(patch == ["text": "Ask about the new job"])
    }
}
