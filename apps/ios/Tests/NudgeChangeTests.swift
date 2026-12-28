import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Changing a nudge's idea (specs/006-nudges, flow 4 and "The API"): rolling the dice, and saving your own words.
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
        + #""writtenBy":"nudge","rerollsLeft":3}"#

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

    // Break: a second roll (a resend tapped again) starting while one is on its way, so the first's answer unlocks the
    // words and the second's then wipes what was typed meanwhile.
    @Test func noSecondRollWhileOneIsOnItsWay() async {
        let (store, transport) = await store(then: [.offline, Self.rolled, Self.today, Self.rolled, Self.today])
        let first = Task { await store.reroll("n1", .surprise) }
        await clock.waitForSleepers()
        #expect(store.rolling == "n1")
        #expect(await store.reroll("n1", .surprise) == "Still rolling…")
        clock.advance(by: .seconds(1))
        #expect(await first.value == nil)
        #expect(store.rolling == nil)
        #expect(sent(transport, to: "/v1/bubbles/n1/reroll").count == 2)
    }

    // A roll whose answer was unreadable may have gone through. Break: trying the same roll again with a new action id
    // uses a second roll (and a second AI call) instead of resending the first.
    @Test func theSameRollAfterAnUnknownOutcomeIsAResend() async {
        let (store, transport) = await store(then: [.json(.ok, "{not json"), Self.today, Self.rolled, Self.today])
        #expect(await store.reroll("n1", .surprise) == "Couldn't get another idea · Try again")
        #expect(await store.reroll("n1", .surprise) == nil)
        let rolls = sent(transport, to: "/v1/bubbles/n1/reroll")
        #expect(rolls.count == 2)
        #expect(Set(rolls.map { $0["actionId"] as? String }).count == 1)
    }

    // Break: the sheet keeping its draft over the new idea until Today's reread (slow on a bad line) comes back.
    @Test func theRolledIdeaShowsBeforeTodayIsReadAgain() async {
        let (store, transport) = await store(then: [Self.rolled, Self.today])
        var todayReadsWhenRolled: Int?
        let answer = await store.reroll("n1", .surprise) {
            todayReadsWhenRolled = transport.requests.filter { $0.path == "/v1/today" }.count
        }
        #expect(answer == nil)
        #expect(todayReadsWhenRolled == 1)
        #expect(transport.requests.filter { $0.path == "/v1/today" }.count == 2)
    }

    // Break: a roll that went through (and used a roll) showing the old idea, or the old kind's stars (a Call's 40 for
    // what is now a Text), when Today's next read fails.
    @Test func aRollShowsEvenWhenTodayCantBeRead() async {
        let bubble = Self.bubble.replacingOccurrences(of: "Ask how the week went", with: "Grab a coffee")
            .replacingOccurrences(of: #""countsAs":"call","stars":40"#, with: #""countsAs":"text","stars":10"#)
        let (store, _) = await store(then: [
            .json(.ok, #"{"bubble":\#(bubble),"rerollsLeft":2}"#), .json(.internalServerError, "{}"),
            .json(.internalServerError, "{}"), .json(.internalServerError, "{}"),
        ])
        #expect(await store.reroll("n1", .surprise) == nil)
        let shown = store.board?.days.first?.open.first
        #expect(shown?.title == "Grab a coffee")
        #expect(shown?.stars == 10)
        #expect(shown?.nudge?.rerollsLeft == 2)
    }

    // specs/006-nudges, "When a call fails" and "The API": each no from the server in the spec's words, and the
    // roll isn't used. Break: a reason read wrongly, or a 503 (Nudge's AI down) shown as saved or as a bare error.
    @Test(arguments: [
        (409, "daily_limit", "More ideas at 3 AM"),
        (409, "no_rerolls_left", "No more ideas for Noah this time"),
        (409, "not_open", "It was already answered."),
        (409, "not_rhythm", "It was already answered."),
        (503, "nudge_unavailable", "Couldn't get another idea · Try again"),
    ])
    func aRefusedRollSaysWhy(status: Int, error: String, words: String) async {
        let no = FakeServer.Answer.json(.init(code: status), #"{"error":"\#(error)"}"#)
        let (store, _) = await store(then: [no, Self.today])
        #expect(await store.reroll("n1", .surprise) == words)
    }

    // Tim, 2026-12-27: the line names the friend. Break: "No more ideas for  this time" once their bubble has left
    // Today.
    @Test func noRollsLeftWithNobodyToNameStillReads() async {
        let no = FakeServer.Answer.json(.init(code: 409), #"{"error":"no_rerolls_left"}"#)
        let (store, _) = await store(then: [no, Self.today])
        #expect(await store.reroll("gone", .surprise) == "No more ideas for them this time")
    }

    // Spec 010, decision 8 and "What Allow covers": a reroll before Allow asks with the consent sheet; Allow saves it and
    // rolls again, the same roll. Break: the toast "Send Nudge a message" with no way to Allow from the sheet.
    @Test func aRerollBeforeAllowAsksThenAllowRollsAgain() async throws {
        let noConsent = FakeServer.Answer.json(.conflict, #"{"error":"no_consent"}"#)
        let (store, transport) = await store(then: [
            noConsent, Self.today, .json(.noContent, ""), Self.rolled, Self.today,
        ])
        #expect(await store.reroll("n1", .surprise) == nil)
        #expect(store.rollWaitingOnConsent?.id == "n1")
        #expect(await store.allowRoll() == nil)
        #expect(store.rollWaitingOnConsent == nil)
        let rolls = sent(transport, to: "/v1/bubbles/n1/reroll")
        #expect(rolls.count == 2)
        #expect(rolls.last?["how"] as? String == "surprise")
        #expect(sent(transport, to: "/v1/agent/consent").first?["allow"] as? Bool == true)
    }

    // Not now leaves the nudge as it was: no roll, the answer sent to the server. Break: Not now rolling anyway, or
    // the sheet staying up.
    @Test func notNowOnARerollLeavesTheNudgeAsItWas() async throws {
        let noConsent = FakeServer.Answer.json(.conflict, #"{"error":"no_consent"}"#)
        let (store, transport) = await store(then: [noConsent, Self.today, .json(.noContent, "")])
        _ = await store.reroll("n1", .surprise)
        await store.notNowRoll()
        #expect(store.rollWaitingOnConsent == nil)
        #expect(sent(transport, to: "/v1/bubbles/n1/reroll").count == 1)
        #expect(sent(transport, to: "/v1/agent/consent").first?["allow"] as? Bool == false)
    }

    // spec "The API": Tell Nudge sends your words, at most 300 characters. Break: the words dropped (a plain roll),
    // or a long message sent whole and refused with a 400.
    @Test func tellNudgeSendsYourWordsUpTo300() async {
        let (store, transport) = await store(then: [Self.rolled, Self.today])
        _ = await store.reroll("n1", .tell("  " + String(repeating: "a", count: 320)))
        let roll = sent(transport, to: "/v1/bubbles/n1/reroll").first
        #expect(roll?["how"] as? String == "tell")
        #expect((roll?["words"] as? String)?.count == 300)
        // The server counts UTF-16 units: 200 "é" typed as e and an accent are 400. Break: 300 letters (600 units)
        // sent and refused with a 400 instead of a roll.
        let decomposed = NudgeCalls.told(String(repeating: "e\u{0301}", count: 200))
        #expect(decomposed.utf16.count == 300 && decomposed.count == 150)
    }

    // Break: the dice still saying "More ideas at 3 AM" after 3 AM, while the sheet stayed open over the reset.
    @Test func aPauseIsReadAgainBeforeSayingSo() async {
        let paused = FakeServer.Answer.json(
            .ok, Self.todayJSON.replacingOccurrences(of: #""rerollsPaused":false"#, with: #""rerollsPaused":true"#))
        let (store, _) = await store(then: [paused, Self.today])
        #expect(await store.stillPaused())
        #expect(await store.stillPaused() == false)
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
        #expect(await store.change("n1", actionId: "a1", from: before, to: after) == .saved(changeId: nil))
        let patch = sent(transport, to: "/v1/bubbles/n1").first
        #expect(patch == ["text": "Ask about the new job"])
    }

    // Edit in place (specs/013-edit-in-place): a roll while your words are being saved. Break: the roll sent while the
    // save is out, so the save lands after it and puts your words back over Nudge's idea, or a late answer (or a Try
    // again) showing the older words over the rolled ones.
    @Test func aRollIsNeverOverwrittenByASaveThatWasOut() async throws {
        let rolledBubble = Self.bubble.replacingOccurrences(of: "Ask how the week went", with: "Grab a coffee")
        let mine = Self.bubble.replacingOccurrences(of: "Ask how the week went", with: "Ask about the new job")
        let held = FakeServer.Held(.json(.ok, #"{"bubble":\#(mine),"changeId":null}"#))
        let (store, transport) = await store(then: [
            .held(held), Self.today, .json(.ok, #"{"bubble":\#(rolledBubble),"rerollsLeft":2}"#),
            .json(.ok, Self.todayJSON.replacingOccurrences(of: "Ask how the week went", with: "Grab a coffee")),
        ])
        let edits = store.editing("n1", promise: false, from: Self.before)
        var mineFields = Self.before
        mineFields.text = "Ask about the new job"
        edits.change(mineFields)
        await clock.waitForSleepers()
        clock.advance(by: InPlaceEdits.quiet)
        await held.sent()
        let rolling = Task { await store.reroll("n1", .surprise) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(sent(transport, to: "/v1/bubbles/n1/reroll").isEmpty, "The roll waits for the save that's out")
        held.release()
        #expect(await rolling.value == nil)
        let paths = transport.requests.map(\.path).filter { $0 != "/v1/today" }
        #expect(paths == ["/v1/bubbles/n1", "/v1/bubbles/n1/reroll"])
        #expect(store.board?.days.first?.open.first?.title == "Grab a coffee")
        #expect(store.inPlace["n1"] == nil, "The sheet shows the roll, not the words it had")
    }

    // Code review, 2026-12-16: a roll that doesn't go through leaves your words as they were. Break: tapping the dice
    // throwing away words not yet saved (here still being typed) though the roll was refused.
    @Test func aRefusedRollKeepsYourWords() async {
        let no = FakeServer.Answer.json(.init(code: 409), #"{"error":"no_rerolls_left"}"#)
        let (store, _) = await store(then: [no, Self.today])
        let edits = store.editing("n1", promise: false, from: Self.before)
        edits.typing = true
        var mine = Self.before
        mine.text = "Ask about the new job"
        edits.change(mine)
        #expect(await store.reroll("n1", .surprise) == "No more ideas for Noah this time")
        #expect(store.inPlace["n1"]?.shown.text == "Ask about the new job")
    }

    // Spec 007, "The API": a draft goes when the suggestion it was written for changes. Break: Text Noah still showing
    // the message about the old suggestion; or one you've edited lost because only the kind changed or a roll failed.
    @Test func aDraftGoesOnlyWhenItsWordsDo() async {
        let saved = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble),"changeId":null}"#)
        var words = Self.before
        words.text = "Ask about the new job"
        var kind = Self.before
        kind.countsAs = .text
        let refused = FakeServer.Answer.json(.init(code: 409), #"{"error":"no_rerolls_left"}"#)

        let (typed, _) = await store(then: [saved, Self.today, saved, Self.today])
        write(typed)
        _ = await typed.change("n1", actionId: "a1", from: Self.before, to: kind)
        #expect(typed.drafts.keys.sorted() == ["n1 noah", "n10 noah"])
        _ = await typed.change("n1", actionId: "a2", from: Self.before, to: words)
        #expect(typed.drafts.keys.sorted() == ["n10 noah"])

        let (another, _) = await store(then: [refused, Self.today, Self.rolled, Self.today])
        write(another)
        _ = await another.reroll("n1", .surprise)
        #expect(another.drafts.keys.sorted() == ["n1 noah", "n10 noah"])
        _ = await another.reroll("n1", .surprise)
        #expect(another.drafts.keys.sorted() == ["n10 noah"])
    }

    /// A draft for Noah on this nudge, and one on another.
    private func write(_ store: TodayStore) {
        for id in ["n1", "n10"] {
            store.drafts["\(id) noah"] = TextDraftDesk(
                api: store.api, bubble: id, friend: "noah", clock: clock, retryPause: .zero)
        }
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
        #expect(await gone.change("n1", actionId: "a1", from: Self.before, to: after) == .saved(changeId: nil))
        let (lost, _) = await store(then: [.json(.ok, "{not json"), Self.today])
        #expect(await lost.change("n1", actionId: "a1", from: Self.before, to: after) == .failed)
        // Only what the save changed is checked: Details saved while the title changed elsewhere went through.
        var details = Self.before
        details.details = "And the commute"
        let both = FakeServer.Answer.json(
            .ok,
            Self.todayJSON.replacingOccurrences(of: "Ask how the week went", with: "Call Noah")
                .replacingOccurrences(of: #""details":"""#, with: #""details":"And the commute""#))
        let (elsewhere, _) = await store(then: [.json(.ok, "{not json"), both])
        #expect(await elsewhere.change("n1", actionId: "a1", from: Self.before, to: details) == .saved(changeId: nil))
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
        #expect(await store.change("n1", actionId: "a1", from: Self.before, to: after) == .saved(changeId: nil))
        let shown = store.board?.days.first?.open.first
        #expect(shown?.title == "Call Noah" && shown?.nudge?.details == "And the commute")
        #expect(shown?.countsAs == .text && shown?.stars == 10)
    }

    /// Noah's rhythm nudge kept with Did it, which renews his rhythm (next due Dec 27); `then` answers what follows.
    private func keptNoah(
        then answers: [FakeServer.Answer] = [], stillWant: String = "null", before: (TodayStore) -> Void = { _ in }
    ) async throws -> TodayStore {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"changeId":"change-1","#
                + #""rhythmRenewed":[{"friendId":"noah","shortName":"Noah","nextDueOn":"2026-12-27"}],"#
                + #""stillWant":\#(stillWant)}"#
        )
        let (store, _) = await store(then: [kept, Self.today] + answers)
        let item = try #require(store.board?.days.first?.open.first?.answering(on: "2026-12-13"))
        before(store)
        await store.keep(item)
        return store
    }

    private static let renewed = TodayStore.Pill.Kind.renewed("Caught up with Noah · next due Dec 27")

    /// Six seconds on, once the done pill's timer and the renewed line's are both waiting, and the line has had its go.
    private func undoWindowPasses(_ store: TodayStore, waiting: Int = 2) async {
        await clock.waitForSleepers(waiting)
        clock.advance(by: NudgeMotion.undoWindow)
        await store.renewing?.value
    }

    // Board "F5 done pills" (DECIDED 2026-12-12): after Did it, "Caught up with Noah · next due Dec 27" shows
    // once the done pill's Undo is gone, never over it. Break: shown at once (covering Undo), or never.
    @Test func theRenewedRhythmShowsAfterTheDonePill() async throws {
        let store = try await keptNoah()
        #expect(store.pill?.kind == .done(.call, "Noah", stars: 40, keptYourWord: 0))
        await undoWindowPasses(store)
        #expect(store.pill?.kind == Self.renewed)
    }

    // Spec F5 (frame Sheet/rhythm-kept · still want to?): when the rhythm nudge that floated off had your own words,
    // the renewed line tops a sheet asking "Still want to do this?" about them, for that friend. Break: no sheet, the
    // sheet over the done pill's Undo, or the wrong friend or words on it.
    @Test func yourOwnWordsAskStillWant() async throws {
        let store = try await keptNoah(
            stillWant: #"{"bubbleId":"rhythm-1","friendId":"noah","text":"Ask about the wedding"}"#)
        #expect(store.sheet == nil)
        await undoWindowPasses(store)
        guard case .stillWantNudge(let asked) = store.sheet else {
            Issue.record("no Still want sheet")
            return
        }
        #expect(asked.renewed == "Caught up with Noah · next due Dec 27")
        #expect(asked.text == "Ask about the wedding" && asked.friend.id == "noah")
        #expect(store.pill?.kind != Self.renewed)
    }

    // The spec: "leaving Today first skips it". Break: the line showing over Friends 6 s after you switched tabs, or
    // when the save came back after you had left.
    @Test func noRenewedRhythmAfterLeavingToday() async throws {
        let left = try await keptNoah()
        left.leftToday()
        await undoWindowPasses(left)
        #expect(left.pill?.kind != Self.renewed)
        let leftFirst = try await keptNoah(before: { $0.leftToday() })
        #expect(leftFirst.renewing == nil)
    }

    // Break: the line showing after another pill took the done pill's place and has gone by itself (a pill that
    // replaced it, then left, isn't the done pill).
    @Test func noRenewedRhythmAfterAnotherPill() async throws {
        let store = try await keptNoah()
        store.show(.note("Skipped", detail: nil), shownFor: .seconds(1))
        await clock.waitForSleepers(3)
        clock.advance(by: .seconds(1))
        await undoWindowPasses(store, waiting: 2)
        #expect(store.pill?.kind != Self.renewed)
    }

    // An Undo takes the renewal back too. Break: the line still shows 6 s later for a rhythm that wasn't renewed.
    @Test func noRenewedRhythmAfterUndo() async throws {
        let undone = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble)}"#)
        let store = try await keptNoah(then: [undone, Self.today])
        let undo = try #require(store.pill?.undo)
        await store.undo(undo)
        await undoWindowPasses(store)
        #expect(store.pill == nil)
    }
}
