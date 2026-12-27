import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Repeats on the reminder card (specs/016-repeats, rules 1 and 4). Monday Dec 21 2026, 10 AM.
@MainActor struct ReminderCardRepeatTests {
    private static let today = "2026-12-21"
    private static let friday = "2026-12-18"

    private static func tray(_ pick: RepeatPick?, was: RepeatPick? = nil) -> RepeatEdit {
        var edit = RepeatEdit(
            was, words: was == nil ? "Never" : "Every day", day: today, startsOn: today, times: ["09:00"])
        edit.choose(pick)
        return edit
    }

    // Made to repeat after today's 9 AM rang, it still pings at 9 on its other dates, and once. Back to Never, it's as
    // it was. Break: a repeat that never pings, or one that pings twice.
    @Test func aPingThatRangIsEveryDates() throws {
        let now = try #require(ReminderWords.moment(.init(day: Self.today, time: "10:00")))
        let rang = ReminderItem.Ping(day: Self.today, time: "09:00", sent: true)
        var plan = ReminderCardPlan(day: Self.today, pings: [rang])
        plan.setRepeats(true, today: Self.today, now: now)
        #expect(plan.saved == [.init(day: Self.today, time: "09:00")])
        plan.setRepeats(false, today: Self.today, now: now)
        #expect(plan.saved == [rang])
        // Moved to tomorrow first: not on the day before as well (from /code-review).
        plan.move(to: "2026-12-22", now: now)
        plan.setRepeats(true, today: Self.today, now: now)
        #expect(plan.saved == [.init(day: "2026-12-22", time: "09:00")])
    }

    // One left over from Friday, or with no day yet, repeats from today (from /code-review). Break: the server refuses
    // a repeat that starts on a day gone by, and Save never works.
    @Test func itStartsNoEarlierThanToday() {
        let rang = ReminderItem.Ping(day: Self.friday, time: "09:00", sent: true)
        var late = ReminderCardPlan(day: Self.friday, pings: [rang])
        late.setRepeats(true, today: Self.today)
        #expect(late.day == Self.today)
        #expect(late.saved == [.init(day: Self.today, time: "09:00")])
        var anytime = ReminderCardPlan(day: nil, pings: [])
        anytime.setRepeats(true, today: Self.today)
        #expect(anytime.day == Self.today)
    }

    // Never on one that repeats is Stop repeating, which asks; on a new one there's nothing to stop. Break: a tap on ✓
    // that ends every later date with nothing asked.
    @Test func neverAsksOnlyWhenItRepeats() {
        let daily = RepeatPick(every: .day)
        var saved = ReminderCardRepeat(saved: "Every day")
        saved.tray = Self.tray(nil, was: daily)
        saved.keep()
        #expect(saved.stopping)
        #expect(saved.line.value == "Every day")
        var new = ReminderCardRepeat()
        new.tray = Self.tray(daily)
        new.keep()
        #expect(new.line.value == "Every day")
        new.tray = Self.tray(nil)
        new.keep()
        #expect(!new.stopping)
        #expect(new.line.value == "Never")
    }

    // Every Mon on a card moved to Wednesday is Every Wed; a saved repeat keeps its own days, since only this date
    // moves. Break: a first date on a day the repeat doesn't have, or every date moved with one.
    @Test func aNewDayMovesOnlyARepeatNotSavedYet() {
        let mondays = RepeatPick(every: .week, weekdays: [1])
        for (saved, days) in [(nil, [3]), ("Every day", [1])] {
            var card = ReminderCardRepeat(saved: saved)
            card.tray = Self.tray(mondays, was: saved == nil ? nil : RepeatPick(every: .day))
            card.keep()
            card.moved(to: "2026-12-23")
            #expect(card.picked?.pick?.weekdays == days)
        }
    }

    // Rule 4: "Done 5 of the last 7 days" for a daily one, "times" for any other, nothing before its first date. Break:
    // the line missing from the card, or "days" for one that comes on Mondays.
    @Test func howItsGoingIsAsComingUpSays() async {
        let body = [("a", "day", #"{"done":5,"of":7}"#), ("b", "month", #"{"done":3,"of":4}"#), ("c", "day", "null")]
            .map { id, every, recent in
                ChangeRepeatingReminderTests.regular
                    .replacingOccurrences(of: #""id":"g1""#, with: #""id":"\#(id)""#)
                    .replacingOccurrences(of: #""every":"day""#, with: #""every":"\#(every)","monthDay":22"#)
                    .replacingOccurrences(of: #""recent":null"#, with: #""recent":\#(recent)"#)
            }
        let comingUp = ComingUpStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"),
                transport: StubTransport(
                    json: #"{"days":[],"months":[],"noDayYet":[],"repeating":[\#(body.joined(separator: ","))]}"#),
                accessToken: { realToken }))
        await comingUp.load()
        #expect(comingUp.repeats["a"]?.history == "Done 5 of the last 7 days")
        #expect(comingUp.repeats["b"]?.history == "Done 3 of the last 4 times")
        #expect(comingUp.repeats["c"] != nil && comingUp.repeats["c"]?.history == nil)
    }
}
