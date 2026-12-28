import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A promise's "Time of day" (specs/012-reminders, point 7 and "Smaller rules").
struct TimeOfDayTests {
    /// Saturday, December 26, 2026, by the clock in Toronto.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .gmt
        return calendar
    }()
    private let today = "2026-12-26"

    private func passed(on day: String, _ hour: Int, _ minute: Int = 0, nextDate: Bool = false) throws -> Set<DayPart> {
        let now = try #require(
            Self.calendar.date(
                from: DateComponents(year: 2026, month: 12, day: nextDate ? 27 : 26, hour: hour, minute: minute)))
        return TimeOfDay.passed(on: day, today: today, now: now, calendar: Self.calendar)
    }

    // Break: a part of today closing at another hour than the spec's, or Evening closing at midnight.
    @Test func aPartOfTodayCloses() throws {
        #expect(try passed(on: today, 11, 59) == [])
        #expect(try passed(on: today, 12) == [.morning])
        #expect(try passed(on: today, 16, 59) == [.morning])
        #expect(try passed(on: today, 17) == [.morning, .afternoon])
        // After midnight it's still today's evening, until the day ends at 3 AM.
        #expect(try passed(on: today, 2, 59, nextDate: true) == [.morning, .afternoon])
    }

    // Break: today's rule shutting the parts of a day to come.
    @Test func aDayToComeHasEveryPart() throws {
        #expect(try passed(on: "2026-12-27", 22) == [])
        #expect(try passed(on: "2026-12-27", 1, nextDate: true) == [])
    }

    // Break: a ping on the promise's day naming the day, one on another day not naming it, or the 7-days-before ping
    // missing from the line.
    @Test(
        arguments: [
            ([], "2026-12-30", "No reminder"),
            ([("2026-12-30", "17:00")], "2026-12-30", "Reminds you at 5 PM"),
            ([("2026-12-27", "09:00")], "2026-12-30", "Reminds you tomorrow at 9 AM"),
            ([("2026-12-29", "20:30")], "2026-12-30", "Reminds you Tue at 8:30 PM"),
            ([("2026-12-30", "09:00"), ("2026-12-30", "17:00")], "2026-12-30", "Reminds you at 9 AM and 5 PM"),
            (
                [("2027-01-02", "09:00"), ("2027-01-09", "17:00")], "2027-01-09",
                "Reminds you Sat, Jan 2 at 9 AM, and at 5 PM on the day"
            ),
            // A week before, on the promise's own weekday, "Tue" would read as the promise's day.
            (
                [("2026-12-29", "09:00"), ("2027-01-05", "17:00")], "2027-01-05",
                "Reminds you Tue, Dec 29 at 9 AM, and at 5 PM on the day"
            ),
            ([("2026-12-27", "09:00")], "2027-01-03", "Reminds you tomorrow at 9 AM"),
            // Before 3 AM it's the next date by the clock, and said so.
            ([("2026-12-31", "00:30")], "2026-12-30", "Reminds you Thu at 12:30 AM"),
            // Soonest first, so that one comes last.
            (
                [("2026-12-30", "17:00"), ("2026-12-31", "00:30")], "2026-12-30",
                "Reminds you at 5 PM, and Thu at 12:30 AM"
            ),
        ] as [([(String, String)], String, String)])
    func theLineSaysWhen(_ pings: [(String, String)], _ day: String, _ words: String) {
        let toCome = pings.map { ReminderItem.Ping(day: $0.0, time: $0.1) }
        #expect(TimeOfDay.reminds(toCome, day: day, today: today) == words)
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        // As the phone's own clock has it, which is what a ping's moment is read by.
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: hour, minute: minute))
            ?? .distantPast
    }

    private func leo(on day: String, time: String? = nil, _ part: DayPart? = nil) -> PromiseCalls.Fields {
        var fields = PromiseCalls.Fields(
            text: "Call Leo", details: "", countsAs: .call, day: day, time: time, place: "", friendIds: ["leo"])
        if let part { fields.partOfDay = part }
        return fields
    }

    // Spec 012, point 7 and "Smaller rules". Break: the line saying another time than the reminder the server makes.
    @Test func theLineKnowsTheDefaultAtTheTap() {
        let expected = { fields, now in
            TimeOfDay.expected(fields, today: "2026-12-26", now: now).map { "\($0.day) \($0.time)" }
        }
        #expect(expected(leo(on: "2026-12-30", .afternoon), at(10)) == ["2026-12-30 13:00"])
        #expect(expected(leo(on: "2026-12-30", time: "19:00"), at(10)) == ["2026-12-30 18:00"])
        // More than 7 days ahead: 7 days before, and the part's own time on the day.
        #expect(expected(leo(on: "2027-01-09", .evening), at(10)) == ["2027-01-02 09:00", "2027-01-09 17:00"])
        // 5 PM has gone by and Evening hasn't: an hour from now. An exact time an hour before, or at it once that's gone.
        #expect(expected(leo(on: "2026-12-26", .evening), at(19, 10)) == ["2026-12-26 20:10"])
        // With no time of day, 9 AM, or an hour from now once that's gone.
        #expect(expected(leo(on: "2026-12-26"), at(10, 20)) == ["2026-12-26 11:20"])
        #expect(expected(leo(on: "2026-12-26", time: "19:00"), at(18, 30)) == ["2026-12-26 19:00"])
        #expect(expected(leo(on: "2026-12-26", time: "19:00"), at(20)) == [])
    }

    // A phone set to the Buddhist calendar, where 2026 is 2569. Break: a ping 543 years away.
    @Test func anHourFromNowIsOnTheUsualCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = .current
        let late = TimeOfDay.late(leo(on: "2026-12-26", .evening), now: at(19, 10), calendar: buddhist)
        #expect(late.map { "\($0.day) \($0.time)" } == ["2026-12-26 20:10"])
    }

    // Break: a tap on another part changing a reminder you moved or turned off yourself, or a default one staying at the
    // old part's time until the save is back.
    @Test func aMadePromisesReminderFollowsThePart() {
        let reminder = { (ping: String, on: Bool) in
            ReminderItem(
                id: "r1", what: "Call Leo", details: "", day: "2026-12-30",
                pings: [.init(day: "2026-12-30", time: ping)], on: on)
        }
        let (morning, evening) = (leo(on: "2026-12-30", .morning), leo(on: "2026-12-30", .evening))
        let after = { TimeOfDay.expected($0, from: morning, to: $1, today: "2026-12-26", now: at(10)) }
        #expect(after(reminder("09:00", true), evening).pings.map(\.time) == ["17:00"])
        #expect(after(reminder("08:15", true), evening).pings.map(\.time) == ["08:15"])
        #expect(after(reminder("09:00", false), evening).on == false)
        // Cleared: no reminder.
        #expect(after(reminder("09:00", true), leo(on: "2026-12-30")).on == false)
    }
}
