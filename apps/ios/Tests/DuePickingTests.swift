import Foundation
import Testing

@testable import Nudge

/// What "Due day and pings" picks for a tray row, sends and says (spec 012, "The due day tray"), on Mon, Dec 14 2026 at
/// 10 AM.
@MainActor struct DuePickingTests {
    private typealias Ping = ReminderItem.Ping
    private let today = "2026-12-14"
    private let six = Ping(day: "2026-12-14", time: "18:00")
    private let now: Date

    init() throws { now = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00"))) }

    /// `own`: its due day is its own, not only its last ping's.
    private func picking(_ day: String?, _ pings: [Ping] = [], own: Bool = true, at now: Date? = nil) -> DuePicking {
        DuePicking(
            ReminderItem(
                id: "r1", friendId: nil, what: "Return the library book", details: "", happensOn: own ? day : nil,
                day: day, pings: pings, daysLate: nil), today: today, now: now ?? self.now)
    }

    private func sent(_ due: DuePicking) -> ReminderDraft {
        var fields = ReminderDraft(happensOn: due.reminder.happensOn, pings: due.reminder.pings)
        due.save(to: &fields)
        return fields
    }

    /// Another day takes the pings with it, each as early as before, and the row, the bar and the pill all say so.
    /// Break: the ping left on its old day, or a pill that says less than what moved.
    @Test func anotherDayTakesItsPings() {
        var due = picking("2026-12-16", [Ping(day: "2026-12-15", time: "18:00")])
        #expect(!due.changed && due.detail == nil && due.pill == nil)
        due.pick("2026-12-17", now: now)
        let wednesday = [Ping(day: "2026-12-16", time: "18:00")]
        #expect(due.shown.day == "2026-12-17" && due.shown.pings == wednesday)
        #expect(sent(due).happensOn == "2026-12-17" && sent(due).pings == wednesday)
        #expect(due.detail == "Thu, Dec 17 · was Wed")
        #expect(due.pill?.title == "Moved to Thu, Dec 17" && due.pill?.detail == "Pings you Wed at 6 PM")
        due.pick(today, now: now)
        #expect(due.pill?.title == "Moved to today" && due.pill?.detail == nil, "The day before has gone by")
        due.pick("2026-12-16", now: now)
        #expect(!due.changed, "Back where it was, there's nothing to send")
    }

    /// A day from More… takes the last tile, so there are always 5. Break: the day picked not on any tile.
    @Test func aLaterDayTakesTheLastTile() {
        var due = picking(today)
        #expect(due.tiles == (14...18).map { "2026-12-\($0)" })
        due.month = true
        due.pick("2026-12-28", now: now)
        #expect(due.tiles == (14...17).map { "2026-12-\($0)" } + ["2026-12-28"] && !due.month)
        #expect(due.detail == "Mon, Dec 28 · was today")
        #expect(picking("2026-12-30").tiles.last == "2026-12-30")
    }

    /// Yesterday's opens on today, so ✓ does what the tray shows; moved to tomorrow, the ping that rang rings again.
    /// Break: ✓ sending a day gone by, which the server refuses, or the one that rang lost.
    @Test func aDayGoneByOpensOnToday() {
        let rang = Ping(day: "2026-12-13", time: "17:00", sent: true)
        var due = picking("2026-12-13", [rang])
        #expect(due.shown.day == today && due.detail == "Mon, Dec 14 · was Sun")
        #expect(due.pill?.title == "Moved to today" && due.pill?.detail == "Pings you today at 5 PM")
        due.pick("2026-12-15", now: now)
        let tomorrow = Ping(day: "2026-12-15", time: "17:00")
        #expect(sent(due).happensOn == "2026-12-15" && sent(due).pings == [rang, tomorrow])
    }

    /// Only a ping changed: its due day stays, sent too when it had none of its own. Break: a reminder due today
    /// following its ping to another day.
    @Test(arguments: [true, false]) func aPingAloneLeavesTheDay(own: Bool) {
        var due = picking("2026-12-16", [Ping(day: "2026-12-16", time: "18:00")], own: own)
        due.open(0, now: now)
        due.ping?.choose(.dayBefore, day: "2026-12-16")
        due.ping?.time = "21:00"
        let tuesday = [Ping(day: "2026-12-15", time: "21:00")]
        #expect(due.shown.pings == tuesday && !due.changed, "The row shows it, and it isn't kept until its ✓")
        due.keepPing(now: now)
        #expect(due.ping == nil && sent(due).happensOn == "2026-12-16" && sent(due).pings == tuesday)
        #expect(due.detail == "Pings Tue 9 PM · was Wed 6 PM")
        #expect(due.pill?.title == "Pings you Tue at 9 PM" && due.pill?.detail == nil)
    }

    /// A ping before 3 AM is said by the day on the clock (Tim, 2026-12-25), on Monday morning and at 1 AM on Tuesday,
    /// when today is still Monday. Break: Tuesday's 2 AM as "Pings 2 AM" in the bar or "Pings you today" in the pill.
    @Test(arguments: [Ping(day: "2026-12-14", time: "10:00"), Ping(day: "2026-12-15", time: "01:00")])
    func aPingAfterMidnightSaysItsDay(at clock: ReminderItem.Ping) throws {
        let now = try #require(ReminderWords.moment(clock))
        var due = picking(today, [Ping(day: "2026-12-15", time: "01:30")], at: now)
        due.open(0, now: now)
        due.ping?.time = "02:00"
        due.keepPing(now: now)
        #expect(due.detail == "Pings Tue 2 AM · was Tue 1:30 AM" && due.pill?.title == "Pings you Tue at 2 AM")
    }

    /// A new ping before the one there is the next one, so the row says it while it's picked (from /code-review). Break:
    /// the row on "Pings 6 PM" with 11 AM on the clock.
    @Test func theRowSaysTheSoonestPing() {
        var due = picking(today, [six])
        due.open(nil, now: now)
        #expect(ReminderWords.rowLine(due.shown, today: today, now: now) == ("Due today", "Pings 11 AM"))
    }

    /// × on a ping puts back only that ping; the day picked before it stays. Break: × closing or undoing it all.
    @Test func puttingAPingBackKeepsTheDay() {
        var due = picking(today, [six])
        due.pick("2026-12-15", now: now)
        due.open(0, now: now)
        due.ping?.time = "08:00"
        due.ping = nil
        #expect(due.shown.day == "2026-12-15" && due.shown.pings == [Ping(day: "2026-12-15", time: "18:00")])
    }

    /// The bar and the pill for a ping added, removed, or the first one. Break: a pill with nothing to say, so no Undo.
    @Test func pingsAddedAndRemovedAreSaid() {
        var due = picking(today, [six])
        due.open(0, now: now)
        due.removePing()
        #expect(due.detail == "No ping · was 6 PM" && due.pill?.title == "Ping removed" && sent(due).pings == [])
        due = picking(today, [six])
        due.open(nil, now: now)
        due.keepPing(now: now)
        #expect(due.detail == "2 pings · was 1" && due.pill?.title == "Pings you today at 11 AM")
        due = picking(today)
        due.open(nil, now: now)
        due.keepPing(now: now)
        #expect(due.detail == "Pings 11 AM")
    }

    /// No day yet has no pings, and one whose ping rang opens unchanged. Break: ✓ sending it with nothing changed, or
    /// its ping giving it a day again.
    @Test func noDayYetHasNoPings() {
        var due = picking(today, [six])
        due.pick(nil, now: now)
        #expect(sent(due).happensOn == nil && sent(due).pings == [] && due.detail == "No day yet · was today")
        #expect(due.pill?.title == "Moved to No day yet" && due.pill?.detail == nil)
        due = picking(nil, [Ping(day: "2026-12-13", time: "09:00", sent: true)])
        #expect(!due.changed)
        due.pick(today, now: now)
        #expect(due.detail == "Mon, Dec 14 · was no day yet")
    }

    /// One that repeats, at 2:10 AM while today is still Monday: a new ping starts at 9 AM, for its other dates. Moved to
    /// Thursday, its ping a week before has gone by, so the pill says the one that day. Break: 3:10 AM on Tuesday, a time
    /// its repeat can't have, or a pill with a ping last week.
    @Test func aRepeatKeepsPingsThatPassed() throws {
        let night = try #require(ReminderWords.moment(.init(day: "2026-12-15", time: "02:10")))
        var row = picking(today, [Ping(day: "2026-12-07", time: "18:00"), Ping(day: today, time: "09:00")]).reminder
        row.regularId = "g1"
        var due = DuePicking(row, today: today, now: night)
        due.open(nil, now: night)
        #expect(due.ping?.ping(day: today) == Ping(day: today, time: "09:00"))
        due.ping = nil
        due.pick("2026-12-17", now: night)
        #expect(due.pill?.detail == "Pings you Thu at 9 AM")
    }

    /// A time gone by isn't kept: the ping's page stays and says so, also when it passed while the tray was open
    /// (the server refuses it). ✓ replaces the ping it opened on, and no other. Break: a ping lost or sent late.
    @Test func aTimeGoneByOpensAgain() {
        let seven = Ping(day: today, time: "19:00")
        var due = picking(today, [six, seven])
        due.open(0, now: now)
        due.ping?.time = "09:00"
        due.keepPing(now: now)
        #expect(due.ping != nil && due.refused)
        due.ping?.time = "11:00"
        #expect(!due.refused)
        due.keepPing(now: now)
        #expect(due.plan.toCome == [Ping(day: today, time: "11:00"), seven] && !due.reopensPassed(now: now))
        #expect(due.reopensPassed(now: now.addingTimeInterval(3600)) && due.ping?.time == "11:00" && due.refused)
    }
}
