import Foundation
import Testing

@testable import Nudge

/// Reminders in Coming up (specs/012-reminders, point 6, decision 5 and "Smaller rules"; GET /v1/coming-up's items
/// `{ type: "reminder", reminder }` and `noDayYet`).
@MainActor struct ComingUpRemindersTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private static func reminder(_ id: String, _ what: String, day: String?, pings: [(String, String, Bool)] = [])
        -> String
    {
        let pingsJSON = pings.map { #"{"day":"\#($0.0)","time":"\#($0.1)","sent":\#($0.2)}"# }
        let dayJSON = day.map { #""\#($0)""# } ?? "null"
        return #"{"id":"\#(id)","friendId":null,"what":"\#(what)","details":"","happensOn":null,"day":\#(dayJSON),"#
            + #""pings":[\#(pingsJSON.joined(separator: ","))],"promiseId":null,"on":true,"done":false}"#
    }

    private static let dinner =
        #"{"type":"promise","promise":{"id":"p","kind":"promise","nudgeType":null,"text":"Dinner","#
        + #""details":"","countsAs":"meet_up","stars":80,"day":"2026-12-12","time":null,"#
        + #""state":"open","label":"Promise","line":null,"place":null,"firstDay":"2026-12-12","#
        + #""keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friends":[]}}"#

    private func loaded(_ json: String) async -> ComingUpStore {
        let store = ComingUpStore(
            api: APIClient.make(config: config, transport: StubTransport(json: json), accessToken: { realToken }))
        await store.load()
        return store
    }

    private static func item(_ what: String, day: String?, friendId: String? = nil, pings: [ReminderItem.Ping] = [])
        -> ReminderItem
    {
        ReminderItem(
            id: what, friendId: friendId, what: what, details: "Bring the receipt", happensOn: nil, day: day,
            pings: pings)
    }

    // Spec 6: a day keeps its promises and its reminders, a month's days too, and No day yet its own list. Break:
    // reminders dropped as an unknown type, a month's reminders lost, or No day yet not read.
    @Test func readsRemindersOnTheirDaysAndNoDayYet() async {
        let sunday = Self.reminder("r1", "Send Sam the photos", day: "2026-12-13")
        let march = Self.reminder("r2", "Book flights", day: "2027-03-01")
        let json =
            #"{"days":[{"date":"2026-12-12","name":"Sat","items":[\#(Self.dinner),"#
            + #"{"type":"reminder","reminder":\#(sunday)}]}],"#
            + #""months":[{"month":"2027-03","name":"March","count":1,"days":[{"date":"2027-03-01","name":"Mon","#
            + #""items":[{"type":"reminder","reminder":\#(march)}]}]}],"#
            + #""noDayYet":[\#(Self.reminder("r3", "Fix the bike", day: nil))]}"#
        let store = await loaded(json)
        guard case .loaded(let days, let months) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(days.first?.items.map(\.text) == ["Dinner"])
        #expect(days.first?.reminders.map(\.what) == ["Send Sam the photos"])
        #expect(months.first?.days.first?.reminders.map(\.what) == ["Book flights"])
        #expect(store.noDayYet.map(\.what) == ["Fix the bike"])
        #expect(store.countLine == "1 promise · 3 reminders ahead")
    }

    // "Smaller rules": the header leaves out a part that's 0, and counts No day yet with the reminders. Break: "0
    // promises", or "Nothing planned yet" with reminders ahead.
    @Test func theHeaderCountsBoth() async {
        let json =
            #"{"days":[{"date":"2026-12-13","name":"Sun","items":["#
            + #"{"type":"reminder","reminder":\#(Self.reminder("r1", "Call Mom", day: "2026-12-13"))}]}],"#
            + #""months":[],"noDayYet":[]}"#
        #expect(await loaded(json).countLine == "1 reminder ahead")
        #expect(await loaded(#"{"days":[],"months":[],"noDayYet":[]}"#).countLine == "Nothing planned yet")
        // No day yet counts too: the list shows its line. Break: "Nothing planned yet" over "No day yet · 1".
        let noDay = #"{"days":[],"months":[],"noDayYet":[\#(Self.reminder("r2", "Fix the bike", day: nil))]}"#
        #expect(await loaded(noDay).countLine == "1 reminder ahead")
    }

    // Spec 6: the Reminders chip shows only reminders, Promises only promises, and a day with nothing left goes.
    // Break: a filter keeping the other kind, or an empty day header left behind.
    @Test func eachChipShowsItsKind() {
        let day = ComingUpDay(
            date: "2026-12-12",
            items: [
                ComingUpItem(id: "p", text: "Dinner", details: "", countsAs: nil, label: "Promise", friends: [])
            ],
            reminders: [Self.item("Call Mom", day: "2026-12-12")])
        #expect(day.shown(promises: false, reminders: true)?.items == [])
        #expect(day.shown(promises: false, reminders: true)?.reminders.map(\.what) == ["Call Mom"])
        #expect(day.shown(promises: true, reminders: false)?.reminders == [])
        let promisesOnly = ComingUpDay(date: "2026-12-13", items: day.items)
        #expect(promisesOnly.shown(promises: false, reminders: true) == nil)
    }

    // Decision 5: the row shows its next ping still to come: the time on its own day, with the day before it.
    // Break: a sent ping shown, the day left off a ping on another day, or a time shown with none left.
    @Test func theRowShowsItsNextPing() {
        let pings = [
            ReminderItem.Ping(day: "2026-12-11", time: "09:00", sent: true),
            ReminderItem.Ping(day: "2026-12-12", time: "18:00"),
        ]
        #expect(ReminderWords.nextPing(Self.item("a", day: "2026-12-13", pings: pings)) == "Sat 6 PM")
        #expect(ReminderWords.nextPing(Self.item("a", day: "2026-12-12", pings: pings)) == "6 PM")
        let farAhead = [ReminderItem.Ping(day: "2027-02-20", time: "09:00")]
        #expect(ReminderWords.nextPing(Self.item("a", day: "2027-03-01", pings: farAhead)) == "Feb 20 9 AM")
        let allSent = [ReminderItem.Ping(day: "2026-12-11", time: "09:00", sent: true)]
        #expect(ReminderWords.nextPing(Self.item("a", day: "2026-12-13", pings: allSent)) == nil)
    }

    // Spec 6: search finds a reminder by its friend or its words. Break: search reading only promises, or missing the
    // friend's name or the details.
    @Test func searchFindsAReminderByFriendOrWords() {
        let reminder = Self.item("Send the photos", day: "2026-12-13", friendId: "f-sam")
        #expect(reminder.matches("photo", friendName: "Sam Lee"))
        #expect(reminder.matches("receipt", friendName: "Sam Lee"))
        #expect(reminder.matches("sam", friendName: "Sam Lee"))
        #expect(!reminder.matches("Priya", friendName: "Sam Lee"))
        #expect(!reminder.matches("Priya", friendName: nil))
    }
}
