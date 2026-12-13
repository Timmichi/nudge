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
        // Only what the save changed is checked: Details saved while the title changed elsewhere went through.
        var details = Self.before
        details.details = "And the commute"
        let both = FakeServer.Answer.json(
            .ok,
            Self.todayJSON.replacingOccurrences(of: "Ask how the week went", with: "Call Noah")
                .replacingOccurrences(of: #""details":"""#, with: #""details":"And the commute""#))
        let (elsewhere, _) = await store(then: [.json(.ok, "{not json"), both])
        #expect(await elsewhere.change("n1", from: Self.before, to: details) == nil)
    }

    // Break: a save that went through shown with the old words when Today's next read fails, so the sheet looks
    // unsaved (and Save would send it again); or shown with what this phone sent rather than what the server holds
    // (a title changed elsewhere put back, the old kind's stars).
    @Test func savedWordsShowWhenTodayCantBeRead() async {
        var after = Self.before
        after.details = "And the commute"
        after.countsAs = .text
        let held = Self.bubble.replacingOccurrences(of: "Ask how the week went", with: "Call Noah")
            .replacingOccurrences(of: #""details":"""#, with: #""details":"And the commute""#)
            .replacingOccurrences(of: #""countsAs":"call","stars":40"#, with: #""countsAs":"text","stars":10"#)
        let (store, _) = await store(then: [
            .json(.ok, #"{"bubble":\#(held),"changeId":null}"#), .json(.internalServerError, "{}"),
            .json(.internalServerError, "{}"), .json(.internalServerError, "{}"),
        ])
        #expect(await store.change("n1", from: Self.before, to: after) == nil)
        let shown = store.board?.days.first?.open.first
        #expect(shown?.title == "Call Noah" && shown?.nudge?.details == "And the commute")
        #expect(shown?.countsAs == .text && shown?.stars == 10)
    }

    // Break: a field you didn't touch sent back as it read when you started (changing only Details on this phone
    // after Today read a new title from another device saved the old title over it).
    @Test func onlyTheFieldsYouChangedAreSaved() {
        let edit = NudgeEdit(details: "And the commute")
        var elsewhere = Self.before
        elsewhere.text = "Call Noah"
        let draft = edit.applied(to: elsewhere)
        #expect(draft.text == "Call Noah" && draft.details == "And the commute")
    }

    // Break: typing a letter and deleting it leaving an edit behind, so new words from the server (a roll whose
    // answer was lost, another device) show as stale "Edit ·" words, and Save puts the old ones back.
    @Test func wordsBackAsTheyWereAreNoEdit() {
        #expect(NudgeEdit().isEmpty)
        #expect(NudgeEdit(text: "Ask how the week went").applied(to: Self.before) == Self.before)
    }

    // Board "F5 done pills" (DECIDED 2026-12-12): after Did it, "Rhythm with Noah renewed · next due Dec 27" shows
    // once the done pill's Undo is gone, never over it. Break: shown at once (covering Undo), or never.
    @Test func theRenewedRhythmShowsAfterTheDonePill() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"changeId":"change-1","#
                + #""rhythmRenewed":[{"friendId":"noah","shortName":"Noah","nextDueOn":"2026-12-27"}],"stillWant":null}"#
        )
        let (store, _) = await store(then: [kept, Self.today])
        let item = try #require(store.board?.days.first?.open.first?.answering(on: "2026-12-13"))
        await store.keep(item)
        #expect(store.pill?.kind == .done(.call, "Noah", stars: 40, keptYourWord: 0))
        let renewed = TodayStore.Pill.Kind.renewed("Rhythm with Noah renewed · next due Dec 27")
        await clock.waitForSleepers(2)
        clock.advance(by: NudgeMotion.undoWindow)
        for _ in 0..<1000 where store.pill?.kind != renewed { await Task.yield() }
        #expect(store.pill?.kind == renewed)
    }

    // The spec: "leaving Today first skips it". Break: the line showing over Friends 6 s after you switched tabs.
    @Test func noRenewedRhythmAfterLeavingToday() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"changeId":"change-1","#
                + #""rhythmRenewed":[{"friendId":"noah","shortName":"Noah","nextDueOn":"2026-12-27"}],"stillWant":null}"#
        )
        let (store, _) = await store(then: [kept, Self.today])
        let item = try #require(store.board?.days.first?.open.first?.answering(on: "2026-12-13"))
        await store.keep(item)
        store.leftToday()
        await clock.waitForSleepers(1)
        clock.advance(by: NudgeMotion.undoWindow)
        for _ in 0..<1000 { await Task.yield() }
        #expect(store.pill?.kind != .renewed("Rhythm with Noah renewed · next due Dec 27"))
    }

    // An Undo takes the renewal back too. Break: the line still shows 6 s later for a rhythm that wasn't renewed.
    @Test func noRenewedRhythmAfterUndo() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"changeId":"change-1","#
                + #""rhythmRenewed":[{"friendId":"noah","shortName":"Noah","nextDueOn":"2026-12-27"}],"stillWant":null}"#
        )
        let undone = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble)}"#)
        let (store, _) = await store(then: [kept, Self.today, undone, Self.today])
        let item = try #require(store.board?.days.first?.open.first?.answering(on: "2026-12-13"))
        await store.keep(item)
        let undo = try #require(store.pill?.undo)
        await store.undo(undo)
        await clock.waitForSleepers(2)
        clock.advance(by: NudgeMotion.undoWindow)
        for _ in 0..<1000 { await Task.yield() }
        #expect(store.pill == nil)
    }
}
