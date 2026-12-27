import Foundation
import Testing

@testable import Nudge

/// Making a reminder by hand (specs/012-reminders, spec 1 and "Smaller rules"; frame `Sheet/new-reminder · for a
/// friend`): the card's words for its pings, what Save reminder sends, and the day a blank card starts on.
@MainActor struct ReminderMakingTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    // The frame's pings: "Thu · 9 AM" in the week ahead, "Sat, Mar 21 · 9 AM" further out; today and tomorrow by name.
    // Break: a date past next week shown as a bare weekday (which Thu?), or today's ping without its time.
    @Test func pingWordsFollowTheFrame() {
        let today = "2026-12-14"
        #expect(ReminderWords.ping(.init(day: "2026-12-14", time: "18:00"), today: today) == "Today · 6 PM")
        #expect(ReminderWords.ping(.init(day: "2026-12-15", time: "09:00"), today: today) == "Tomorrow · 9 AM")
        // At 1 AM on Tuesday today is still Monday. Break: "Tomorrow · 2 AM" for a ping an hour away.
        #expect(ReminderWords.ping(.init(day: "2026-12-15", time: "02:00"), today: today) == "Tue · 2 AM")
        #expect(ReminderWords.ping(.init(day: "2026-12-17", time: "09:00"), today: today) == "Thu · 9 AM")
        #expect(ReminderWords.ping(.init(day: "2026-12-20", time: "09:30"), today: today) == "Sun · 9:30 AM")
        #expect(ReminderWords.ping(.init(day: "2027-03-21", time: "09:00"), today: today) == "Sun, Mar 21 · 9 AM")
        #expect(ReminderWords.happens("2027-03-28") == "Sun, Mar 28")
    }

    // Save reminder with the default ping not yet read leaves pings out, so the server picks it; No day yet sends an
    // empty list; What is sent without the spaces around it and empty Details is left out. Break: sending `pings: []`
    // for "the default", which makes a No day yet reminder that never pings.
    @Test func saveSendsTheDefaultOrNoDayYet() async throws {
        let reminder =
            #"{"id":"r1","friendId":null,"what":"Gym","details":"","happensOn":null,"day":"2026-12-14","#
            + #""pings":[{"day":"2026-12-14","time":"19:00","sent":false}],"promiseId":null,"on":true,"done":false}"#
        let transport = FakeServer([.json(.created, reminder), .json(.created, reminder)])
        let api = APIClient.make(config: config, transport: transport, accessToken: { realToken })

        let made = await ReminderCalls.make(api, actionId: UUID().uuidString, ReminderDraft(what: "  Gym "))
        guard case .saved(let item) = made else {
            Issue.record("not saved: \(made)")
            return
        }
        #expect(item.pings == [.init(day: "2026-12-14", time: "19:00")])
        let first = try #require(json(transport.bodies[0]))
        #expect(first["what"] as? String == "Gym")
        #expect(first["pings"] == nil)
        #expect(first["details"] == nil)

        _ = await ReminderCalls.make(api, actionId: UUID().uuidString, ReminderDraft(what: "Find a dentist", pings: []))
        let second = try #require(json(transport.bodies[1]))
        #expect((second["pings"] as? [Any])?.isEmpty == true)
    }

    // Spec, "Smaller rules": a blank reminder card starts on the day ＋ Promise would, the day Today's strip shows; from
    // another tab, today (nil). Break: the reminder card always opening on today while you look at Thursday.
    @Test func aBlankCardStartsOnTheStripsDay() async {
        let days = ["2026-12-15", "2026-12-16", "2026-12-17"].map {
            #"{"date":"\#($0)","name":"Day","bubbles":[],"friends":[],"done":0,"total":0}"#
        }
        let transport = FakeServer([
            .json(.ok, #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(days.joined(separator: ","))]}"#)
        ])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        await store.load()
        store.shownDay = "2026-12-17"
        store.newReminder(onToday: true)
        #expect(startDay(store.sheet) == .some("2026-12-17"))
        store.newReminder(onToday: false, friendId: "f1")
        #expect(startDay(store.sheet) == .some(nil))
    }

    // Spec 8, Remind me instead: the card opens with the nudge's friend, words, details and day, and saving it sends the
    // nudge's id, so the server Skips it with the reminder made. A nudge answered meanwhile (409) leaves the card a plain
    // reminder, so Save again makes it. Break: the card saving without the nudge's id (the nudge stays on Today), its
    // details dropped (lost with the Skipped nudge), or every later Save refused again for the same nudge.
    @Test func remindMeInsteadAnswersTheNudge() async throws {
        let store = TodayStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        store.remindInstead(
            of: "n1", friendId: "f1", what: "Ask Sam about the trip", details: "The Lisbon one", day: "2026-12-18")
        guard case .reminder(let friendId, let day, let what, let details, let from) = store.sheet else {
            Issue.record("no reminder card: \(String(describing: store.sheet))")
            return
        }
        #expect(
            [friendId, day, what, details, from] == [
                "f1", "2026-12-18", "Ask Sam about the trip", "The Lisbon one", "n1",
            ])

        let transport = FakeServer([.json(.conflict, #"{"error":"not_open"}"#)])
        let api = APIClient.make(config: config, transport: transport, accessToken: { realToken })
        let draft = ReminderDraft(what: what, details: details, friendId: friendId, fromBubbleId: from)
        let made = await ReminderCalls.make(api, actionId: UUID().uuidString, draft)
        #expect(try #require(json(transport.bodies[0]))["fromBubbleId"] as? String == "n1")
        guard case .refused(let reason) = made else {
            Issue.record("not refused: \(made)")
            return
        }
        #expect(ReminderCalls.why(reason) == "That nudge was answered already. Save again to keep this as a reminder.")
        let plain = try #require(draft.withoutItsNudge(after: reason))
        #expect(plain.fromBubbleId == nil && plain.what == what && plain.details == details)
        #expect(draft.withoutItsNudge(after: "past_ping") == nil)
    }

    private func startDay(_ sheet: TodaySheet?) -> String?? {
        if case .reminder(_, let day, _, _, _) = sheet { return .some(day) }
        return nil
    }

    private func json(_ body: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
    }
}
