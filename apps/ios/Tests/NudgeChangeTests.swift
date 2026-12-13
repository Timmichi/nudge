import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Changing a nudge's idea (specs/006-nudges, flow 4 and "The API"): saving your own words.
@MainActor struct NudgeChangeTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    /// Today with Noah's rhythm nudge, "Ask how the week went", 3 rolls left.
    private static let todayJSON =
        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-13","name":"Sun","bubbles":[\#(bubble)],"#
        + #""friends":[],"done":0,"total":1}]}"#
    private static let today = FakeServer.Answer.json(.ok, todayJSON)

    private static let bubble =
        #"{"id":"n1","kind":"nudge","nudgeType":"rhythm","text":"Ask how the week went","details":"","#
        + #""countsAs":"call","stars":40,"day":"2026-12-13","time":null,"state":"open","label":"Rhythm · due Fri","#
        + #""line":"This, or any catch-up by Fri","place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
        + #""makesUpForBubbleId":null,"friends":[{"id":"noah","shortName":"Noah","state":"open","doneOn":null}],"#
        + #""writtenBy":"nudge","rerollsLeft":3,"notToday":"allowed"}"#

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

    private static let before = PromiseCalls.Fields(
        text: "Ask how the week went", details: "", countsAs: .call, day: "2026-12-13", time: nil, place: "",
        friendIds: ["noah"])

    // An answer that came but couldn't be read may well have saved (Saving.unreadable). Break: "Couldn't save that."
    // for a save that went through, or a silent close for one that didn't; Today, read again, tells which.
    @Test func anUnreadableAnswerIsCheckedAgainstToday() async {
        var after = Self.before
        after.text = "Ask about the new job"
        let saved = FakeServer.Answer.json(
            .ok, Self.todayJSON.replacingOccurrences(of: "Ask how the week went", with: "Ask about the new job"))
        let (gone, _) = await store(then: [.json(.ok, "{not json"), saved])
        #expect(await gone.change("n1", from: Self.before, to: after) == nil)
        let (lost, _) = await store(then: [.json(.ok, "{not json"), Self.today])
        #expect(await lost.change("n1", from: Self.before, to: after) == "Couldn't save · Try again")
    }

    // Break: typing a letter and deleting it leaving an edit behind, so new words from the server (a roll whose
    // answer was lost, another device) show as stale "Edit ·" words, and Save would put the old ones back.
    @Test func wordsBackAsTheyWereAreNoEdit() {
        var typed = Self.before
        typed.text += "s"
        #expect(NudgeDetailsSheet.edit(typed, of: Self.before) == typed)
        #expect(NudgeDetailsSheet.edit(Self.before, of: Self.before) == nil)
    }
}
