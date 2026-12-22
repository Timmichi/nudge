import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// What the promise card sends (specs/005-promises, "The API"): POST /bubbles and PATCH /bubbles/:id.
struct PromiseCallsTests {
    private let api = { (transport: StubTransport) in
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
            accessToken: {
                realToken
            })
    }

    private static let basketball = PromiseCalls.Fields(
        text: "Basketball", details: "", countsAs: .meetUp, day: "2026-12-12", time: "18:00", place: "The park",
        friendIds: ["sam"])

    private func body(_ transport: StubTransport) throws -> [String: AnyHashable] {
        let data = try #require(transport.bodies.first?.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: AnyHashable])
    }

    // Spec "The API": the app's id (so a retry answers with the same promise), friendIds, and no null for a field left
    // out; a place only for Help and Meet up (the database refuses one on a Text). Break: a new id per try, sending
    // an empty details, or a place on a Text promise.
    @Test func makingSendsTheAppsIdAndOnlyWhatsThere() async throws {
        let transport = StubTransport(status: .created, json: "{}")
        var text = Self.basketball
        text.countsAs = .text
        text.text = "  Basketball  "
        _ = await PromiseCalls.make(api(transport), id: "11111111-1111-4111-8111-111111111111", text)
        let sent = try body(transport)
        #expect(transport.requests.first?.path == "/v1/bubbles")
        #expect(sent["id"] as? String == "11111111-1111-4111-8111-111111111111")
        #expect(sent["text"] as? String == "Basketball")
        #expect(sent["friendIds"] as? [String] == ["sam"])
        #expect(sent["time"] as? String == "18:00")
        #expect(sent["details"] == nil)
        #expect(sent["place"] == nil)
    }

    // specs/012-reminders, spec 7 and plan.md "Changed": a promise made with no Remind me row (the chat's card) sends
    // no `reminder` (the server's default); on sends `on: true`, as the server starts one with no time off; switched
    // off sends `on: false`; times picked replace the default. Break: a promise with no time switched on but saved off,
    // the row switched off but the promise still pinging, or picked times dropped for the default.
    @Test func aNewPromiseSendsItsRemindMeRow() async throws {
        let id = "11111111-1111-4111-8111-111111111111"
        let left = StubTransport(status: .created, json: "{}")
        _ = await PromiseCalls.make(api(left), id: id, Self.basketball)
        #expect(try body(left)["reminder"] == nil)
        let on = StubTransport(status: .created, json: "{}")
        _ = await PromiseCalls.make(api(on), id: id, Self.basketball, reminder: .on)
        #expect(try body(on)["reminder"] as? [String: Bool] == ["on": true])
        let off = StubTransport(status: .created, json: "{}")
        _ = await PromiseCalls.make(api(off), id: id, Self.basketball, reminder: .off)
        #expect(try body(off)["reminder"] as? [String: Bool] == ["on": false])
        let picked = StubTransport(status: .created, json: "{}")
        _ = await PromiseCalls.make(
            api(picked), id: id, Self.basketball, reminder: .pings([.init(day: "2026-12-12", time: "17:00")]))
        let reminder = try #require(body(picked)["reminder"] as? [String: Any])
        #expect(reminder["pings"] as? [[String: String]] == [["day": "2026-12-12", "time": "17:00"]])
        #expect(reminder["on"] == nil)
    }

    // Spec 7 ("with no ping still to come it starts off"): when every default time has passed and none was picked,
    // the New promise card's switch shows off, as the server will make it; on with a default not read yet, the server
    // picks the pings. Break: the row showing on while the promise is made with its reminder off.
    @Test func aNewPromiseWithNoTimeLeftShowsRemindMeOff() {
        let five = ReminderItem.Ping(day: "2026-12-12", time: "17:00")
        #expect(!NewReminder.shownOn(on: true, picked: nil, defaults: []))
        #expect(NewReminder.from(on: true, picked: nil, defaults: []) == .off)
        #expect(NewReminder.from(on: true, picked: nil, defaults: nil) == .on)
        #expect(NewReminder.from(on: true, picked: nil, defaults: [five]) == .on)
        #expect(NewReminder.from(on: true, picked: [five], defaults: []) == .pings([five]))
        #expect(NewReminder.from(on: false, picked: [five], defaults: [five]) == .off)
    }

    // Spec 7 (Tim, 2026-12-21): the New promise card's Remind me starts on with a time and off without, and a time
    // picked by hand keeps it on with the promise's time taken away. Break: "Gym, Fri" with no time pinging at 9 AM
    // unasked, "Dinner, Fri 7 PM" starting off, or a ping picked by hand switched off by removing the time.
    @Test func aNewPromiseStartsRemindMeOnOnlyWithATime() {
        let five = ReminderItem.Ping(day: "2026-12-12", time: "17:00")
        #expect(NewReminder.startsOn(time: "19:00", picked: nil))
        #expect(!NewReminder.startsOn(time: nil, picked: nil))
        #expect(NewReminder.startsOn(time: nil, picked: [five]))
    }

    // Tim, 2026-12-21: code never changes a time picked by hand, so a change of day or time keeps the picked ones and
    // takes out only the default ones, which the new default replaces (from /code-review). Break: Thu 9 AM, picked
    // beside the default 6 PM for "Dinner 7 PM", dropped when the time moves, or 6 PM kept for a 9 PM dinner.
    @Test func aNewPromiseKeepsTimesPickedByHand() {
        let thu = ReminderItem.Ping(day: "2026-12-17", time: "09:00")
        let six = ReminderItem.Ping(day: "2026-12-18", time: "18:00")
        #expect(NewReminder.handPicked([thu, six], defaults: [six]) == .init(picked: [thu], joinsDefaults: true))
        #expect(NewReminder.handPicked([thu], defaults: [six]) == .init(picked: [thu], joinsDefaults: false))
        #expect(NewReminder.handPicked([six], defaults: [six]) == .init(picked: nil, joinsDefaults: true))
        let eight = ReminderItem.Ping(day: "2026-12-18", time: "20:00")
        #expect(NewReminder.joined([thu], defaults: [eight]) == [thu, eight])
    }

    // Spec "Moving": a new day goes with an action id (the server's change, which Undo takes back); a change sends only
    // what changed, and clearing the time is `remove: ["time"]`, never null (#126). Break: resending every field
    // (which on its day would trip `locked_on_its_day` for the unchanged day), or a move without its action id.
    @Test func changingSendsOnlyWhatChanged() async throws {
        let transport = StubTransport(json: #"{"bubble":\#(Self.bubble),"changeId":"change-1"}"#)
        var moved = Self.basketball
        moved.day = "2026-12-13"
        moved.time = nil
        let answer = await PromiseCalls.change(
            api(transport), id: "p1", actionId: "22222222-2222-4222-8222-222222222222", from: Self.basketball, to: moved
        )
        let sent = try body(transport)
        #expect(transport.requests.first?.method == .patch)
        #expect(Set(sent.keys) == ["day", "actionId", "remove"])
        #expect(sent["remove"] as? [String] == ["time"])
        guard case .saved(let changeId) = answer else {
            Issue.record("expected it saved, got \(answer)")
            return
        }
        #expect(changeId == "change-1")
    }

    // Spec "Editing": on its day what can change is sent without the day, so it isn't refused as locked. Break: an
    // edit of the words sending the day or an action id.
    @Test func changingTheWordsSendsNoDay() async throws {
        let transport = StubTransport(json: #"{"bubble":\#(Self.bubble)}"#)
        var renamed = Self.basketball
        renamed.text = "Basketball at the park"
        renamed.countsAs = .play
        _ = await PromiseCalls.change(
            api(transport), id: "p1", actionId: "33333333-3333-4333-8333-333333333333", from: Self.basketball,
            to: renamed)
        // Play has no place, so the park goes too.
        #expect(Set(try body(transport).keys) == ["text", "countsAs", "remove"])
        #expect(try body(transport)["remove"] as? [String] == ["place"])
    }

    // A refusal is the server's answer, not something to retry. Break: retrying a 409 forever.
    @Test func aConflictIsAnAnswer() async {
        let transport = StubTransport(status: .conflict, json: #"{"error":"locked_on_its_day"}"#)
        var moved = Self.basketball
        moved.day = "2026-12-13"
        let answer = await PromiseCalls.change(
            api(transport), id: "p1", actionId: "33333333-3333-4333-8333-333333333333", from: Self.basketball, to: moved
        )
        guard case .refused(let reason) = answer else {
            Issue.record("expected a refusal, got \(answer)")
            return
        }
        #expect(reason == "locked_on_its_day")
    }

    private static let bubble =
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
        + #""stars":80,"day":"2026-12-13","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
        + #""firstDay":"2026-12-12","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[]}"#
}
