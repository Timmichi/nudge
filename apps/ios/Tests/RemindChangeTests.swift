import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Remind me on the card of a repeating promise's date, before its save: the card says the reminder the server will make
/// (specs/012-reminders, point 7 and "Smaller rules"; movePromiseReminder), and what you picked is saved as you picked
/// it. Basketball with Sam, on Saturday, December 26, 2026.
struct RemindChangeTests {
    private static let (today, tuesday) = ("2026-12-26", "2026-12-29")

    private func at(_ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(
            ReminderWords.moment(.init(day: Self.today, time: String(format: "%02d:%02d", hour, minute))))
    }

    private func basketball(_ day: String, time: String? = nil, _ part: DayPart? = nil) -> PromiseCalls.Fields {
        .init(
            text: "Basketball", details: "", countsAs: .meetUp, day: day, time: time, partOfDay: part, place: "",
            friendIds: ["sam"])
    }

    private func reminder(on: Bool = true, _ pings: ReminderItem.Ping...) -> ReminderItem {
        .init(id: "rem1", friendId: "sam", what: "Basketball", details: "", day: Self.today, pings: pings, on: on)
    }

    /// "on 2026-12-26 17:00": the switch, and the pings still to come.
    private func says(_ reminder: ReminderItem) -> String {
        ([reminder.on ? "on" : "off"] + PromiseRemindMe.toCome(reminder).map { "\($0.day) \($0.time)" })
            .joined(separator: " ")
    }

    /// What the card says once its promise goes from `before` to `after`, with nothing picked.
    private func shown(
        _ reminder: ReminderItem, _ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields, now: Date
    ) -> String {
        says(RemindChange().shown(on: reminder, from: before, to: after, now: now))
    }

    // Break: "No reminder", or a time gone by, on the card while the server makes another one.
    @Test func theCardSaysWhatTheServerMakes() throws {
        let (evening, untimed) = (basketball(Self.today, .evening), basketball(Self.today))
        // An hour from now, once the default has gone by: Evening's until its day ends, and one with no time's.
        let tomorrow = basketball("2026-12-27", .evening)
        let atFive = reminder(.init(day: "2026-12-27", time: "17:00"))
        #expect(try shown(atFive, tomorrow, evening, now: at(19)) == "on 2026-12-26 20:00")
        #expect(
            try shown(reminder(.init(day: Self.today, time: "17:00")), evening, untimed, now: at(10))
                == "off 2026-12-26 11:00")
        // More than a week ahead: 7 days before too.
        #expect(
            try shown(atFive, tomorrow, basketball("2027-01-09", .evening), now: at(10))
                == "on 2027-01-02 09:00 2027-01-09 17:00")
        // At the promise's time once an hour before has gone by, and none once that has too.
        let atSeven = basketball(Self.today, time: "19:00")
        let nine = reminder(on: false, .init(day: Self.today, time: "09:00"))
        #expect(try shown(nine, untimed, atSeven, now: at(18, 30)) == "on 2026-12-26 19:00")
        #expect(try shown(nine, untimed, basketball(Self.today, time: "14:00"), now: at(18, 30)) == "off")
        // That one is still nobody's pick: with the time taken off, it's off again.
        let late = reminder(.init(day: Self.today, time: "19:00"))
        #expect(try shown(late, atSeven, untimed, now: at(18, 35)) == "off 2026-12-26 19:35")
    }

    // Without the server's `byHand` (one from before it), off with nothing to come may be your own switch, which the
    // server leaves off. Break: a 5 PM reminder promised that never comes.
    @Test func aReminderThatWasOffIsNeverPromised() throws {
        let (atTwo, evening) = (basketball(Self.today, time: "14:00"), basketball(Self.today, .evening))
        #expect(try shown(reminder(on: false), atTwo, evening, now: at(15)) == "off 2026-12-26 17:00")
        let once = try TimeOfDay.expected(reminder(on: false), from: atTwo, to: evening, now: at(15))
        #expect(!once.on)
    }

    // The server says which you changed (`byHand`), so the card says at once what a new time of day does. Break: "No
    // reminder" for a 5 PM that comes, as Morning's 9 AM had gone by before the promise was made; or 5 PM promised after
    // you switched it off.
    @Test func whatYouChangedYourselfIsTheServersToSay() throws {
        let (morning, evening) = (basketball(Self.today, .morning), basketball(Self.today, .evening))
        func answered(_ reminder: ReminderItem, times: Bool = false, switched: Bool = false) -> ReminderItem {
            var reminder = reminder
            reminder.byHand = .init(times: times, switched: switched)
            return reminder
        }
        let goneBy = reminder(on: false)
        #expect(try shown(answered(goneBy), morning, evening, now: at(13)) == "on 2026-12-26 17:00")
        #expect(try shown(answered(goneBy, switched: true), morning, evening, now: at(13)) == "off 2026-12-26 17:00")
        // 11 AM was an hour from when it was made, so nobody picked it.
        let (untimed, eleven) = (basketball(Self.today), ReminderItem.Ping(day: Self.today, time: "11:00"))
        let made = reminder(on: false, eleven)
        #expect(try shown(answered(made), untimed, evening, now: at(10, 30)) == "on 2026-12-26 17:00")
        #expect(try shown(answered(made, times: true), untimed, evening, now: at(10, 30)) == "off 2026-12-26 11:00")
        // Switched on yourself with no time of day, it stays on once Evening is taken off.
        let five = reminder(.init(day: Self.today, time: "17:00"))
        #expect(try shown(answered(five, switched: true), evening, untimed, now: at(8)) == "on 2026-12-26 09:00")
        // It's about the promise as saved. A 9 AM picked for the evening is Morning's own by the time the day changes too,
        // so more than a week ahead it brings the one 7 days before.
        let nine = reminder(.init(day: Self.today, time: "09:00"))
        #expect(
            try shown(answered(nine, times: true), evening, basketball("2027-01-09", .morning), now: at(8))
                == "on 2027-01-02 09:00 2027-01-09 09:00")
    }

    // 7:30 PM today to tomorrow afternoon, at 5:30 PM: today's afternoon is over, but it's saved in two steps and nobody
    // switched it. Break: "No reminder" for a 1 PM the server reminds you of.
    @Test func aNewTimeOfDayWithANewDayRemindsYou() throws {
        let half7 = reminder(.init(day: Self.today, time: "18:30"))
        let (before, after) = (basketball(Self.today, time: "19:30"), basketball("2026-12-27", .afternoon))
        #expect(try shown(half7, before, after, now: at(17, 30)) == "on 2026-12-27 13:00")
    }

    /// Picks `ping` as the only one on a card showing `during`, then changes the card to `after`: what it then says, and
    /// what every date gets.
    private func picking(
        _ ping: ReminderItem.Ping, _ reminder: ReminderItem, from before: PromiseCalls.Fields,
        during: PromiseCalls.Fields, then after: PromiseCalls.Fields
    ) throws -> (says: String, everyDate: [RegularCalls.Ping]?, change: RemindChange) {
        let now = try at(10)
        var after = after
        after.remind = RemindChange(reminder, on: true, toCome: [ping], from: before, to: during, now: now)
        return (
            says(after.remind.shown(on: reminder, from: before, to: after, now: now)),
            after.forEveryDate(from: before).pingsForEveryDate(from: before), after.remind
        )
    }

    // "A reminder you changed by hand stays through both." Break: what you picked turned into the time of day's own
    // reminder, or switched off, by the next tap.
    @Test func whatYouPickStaysThroughTheNextTap() throws {
        let (evening, none) = (basketball(Self.tuesday, .evening), basketball(Self.tuesday))
        let (half3, nine) = (
            ReminderItem.Ping(day: Self.tuesday, time: "15:30"), ReminderItem.Ping(day: Self.tuesday, time: "09:00")
        )
        let atFive = reminder(.init(day: Self.tuesday, time: "17:00"))
        let cleared = try picking(half3, atFive, from: evening, during: evening, then: none)
        #expect(cleared.says == "on 2026-12-29 15:30")
        #expect(cleared.everyDate == [.init(daysBefore: 0, time: "15:30")])
        #expect(cleared.change.on == true)
        // 9 AM picked for the evening is Morning's own time, and still yours.
        let morning = basketball(Self.tuesday, .morning)
        let again = try picking(
            nine, reminder(nine), from: morning, during: evening, then: basketball(Self.tuesday, .afternoon))
        #expect(again.says == "on 2026-12-29 09:00")
        #expect(again.everyDate == [.init(daysBefore: 0, time: "09:00")])
        // Friday 9 AM, picked for a Sunday evening: 2 days before, on every date.
        let (friday, sunday) = ("2027-01-01", basketball("2027-01-03", .evening))
        let fridayNine = ReminderItem.Ping(day: friday, time: "09:00")
        let moved = try picking(
            fridayNine, reminder(on: false, fridayNine), from: basketball(friday), during: sunday, then: sunday)
        #expect(moved.says == "on 2027-01-01 09:00")
        #expect(moved.everyDate == [.init(daysBefore: 2, time: "09:00")])
    }

    // Today's 8:10, an hour from now, is this date's alone. Break: the switch by itself saved with the times as shown, so
    // every Saturday reminds you at 8:10.
    @Test func theSwitchAloneSavesNoTimes() throws {
        let (untimed, evening) = (basketball(Self.today), basketball(Self.today, .evening))
        let nine = reminder(on: false, .init(day: Self.today, time: "09:00"))
        var change = RemindChange()
        try change.turn(on: false, nine, from: untimed, to: evening, now: at(19, 12))
        #expect(change.pings == nil)
        #expect(change.on == false)
        try change.turn(on: true, nine, from: untimed, to: evening, now: at(19, 13))
        #expect(change == RemindChange())
    }

    // Morning's 9 AM has been sent, then it's the evening, with 8 PM added. Break: every evening also at 9 AM.
    @Test func theOldTimeOfDaysOwnPingGoesWithIt() throws {
        let morning = basketball(Self.today, .morning)
        var evening = basketball(Self.today, .evening)
        let nine = reminder(.init(day: Self.today, time: "09:00", sent: true))
        let both = ["17:00", "20:00"].map { ReminderItem.Ping(day: Self.today, time: $0) }
        evening.remind = try RemindChange(nine, on: true, toCome: both, from: morning, to: evening, now: at(10))
        #expect(evening.pingsForEveryDate(from: morning)?.map(\.time) == ["17:00", "20:00"])
    }

    // 6 PM's reminder came at 5 PM, which is Evening's too. At 5:30 it's the evening, with 8 PM added. Break: no later
    // evening reminding you at 5 PM.
    @Test func aPingBothTimesOfDayHaveStays() throws {
        let atSix = basketball(Self.today, time: "18:00")
        var evening = basketball(Self.today, .evening)
        let five = reminder(.init(day: Self.today, time: "17:00", sent: true))
        let eight = ReminderItem.Ping(day: Self.today, time: "20:00")
        evening.remind = try RemindChange(five, on: true, toCome: [eight], from: atSix, to: evening, now: at(17, 30))
        #expect(evening.pingsForEveryDate(from: atSix)?.map(\.time) == ["17:00", "20:00"])
    }
}
