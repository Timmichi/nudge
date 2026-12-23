import NudgeUI
import Testing

@testable import Nudge

/// The reminder card's What (spec F11a: required, one line; `specs/012-reminders/plan.md`: 1 to 140, a database CHECK).
struct ReminderCardTests {
    /// Break: cutting by characters as a person counts them lets 140 family emoji (980 code points) through, which a
    /// CHECK on `char_length` refuses; dropping a pasted line break glues the words either side ("Samthe"); missing a
    /// Windows line break ("\r\n", one Character) leaves What two lines.
    @Test func whatIsOneLineOfAtMost140CodePoints() {
        #expect(ReminderTextField.fitted("Send Sam\nthe photos", limit: 140) == "Send Sam the photos")
        #expect(ReminderTextField.fitted("Send Sam\r\nthe photos", limit: 140) == "Send Sam the photos")
        #expect(ReminderTextField.fitted("Gym\n", limit: 140) == "Gym")
        #expect(
            ReminderTextField.fitted(String(repeating: "a", count: 141), limit: 140)
                == String(repeating: "a", count: 140))
        // A family is 7 code points: 20 of them (140) fit, a 21st doesn't.
        #expect(
            ReminderTextField.fitted(String(repeating: "👨‍👩‍👧‍👦", count: 21), limit: 140)
                == String(repeating: "👨‍👩‍👧‍👦", count: 20))
    }

    // QA 2026-12-22: details over 2,000 failed every save with "Couldn't save" (the server keeps at most 2,000 UTF-16
    // units). They stop at 2,000, a family emoji is never cut in two, and the counter shows from 1,800. Break: a 2,100
    // paste kept whole, an emoji split into its parts, or the counter missing near the end.
    @Test func detailsStopAt2000() {
        let pasted = String(repeating: "a", count: 2100)
        #expect(ReminderTextField.fittedDetails(pasted).utf16.count == 2000)
        #expect(ReminderTextField.fittedDetails("Gate code 4521\nRing twice") == "Gate code 4521\nRing twice")
        let family = "👨‍👩‍👧‍👦"
        let emoji = ReminderTextField.fittedDetails(String(repeating: "a", count: 1995) + family)
        #expect(emoji == String(repeating: "a", count: 1995))
        #expect(ReminderTextField.counter(for: String(repeating: "a", count: 1799)) == nil)
        #expect(ReminderTextField.counter(for: String(repeating: "a", count: 1880)) == "120 left")
        #expect(ReminderTextField.counter(for: pasted.prefix(2000).description) == "0 left")
    }

    /// Return in What saves (Tim, 2026-12-21), wherever the cursor is, and when autocorrect swaps the last word as it's
    /// pressed; a paste that ends in a line break brings more than a few letters and doesn't (from /code-review on
    /// #746). Break: Return counted only at the very end of the words, or a pasted line saving the card.
    @Test func returnInWhatSaves() {
        #expect(ReminderTextField.returned(old: "Call the dentist", typed: "Call the dentist\n"))
        #expect(ReminderTextField.returned(old: "Call the denti", typed: "Call the dentist\n"))
        #expect(ReminderTextField.returned(old: "Call the dentist", typed: "Call\n the dentist"))
        #expect(ReminderTextField.returned(old: "Call the dentsit", typed: "Call the dentist\n"))
        #expect(!ReminderTextField.returned(old: "", typed: "Buy milk\n"))
        #expect(!ReminderTextField.returned(old: "Gym", typed: "Gym\nRun\n"))
    }
}

/// The reminder card's time chip (Tim, 2026-12-21: Remind me folded into the day and time chip).
@MainActor struct ReminderTimeChipTests {
    // Board "Exploring · quick reminders", Mon Dec 21: "10:41 AM" today, "Fri · 9 AM" another day, and the first ping
    // still to come leads. Break: the chip showing a ping already gone by, dropping the day on another day, or hiding
    // that there's a second ping.
    @Test func theChipSaysTheNextPing() throws {
        let nine = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "09:41")))
        let today = "2026-12-21"
        #expect(ReminderWords.chip([.init(day: today, time: "10:41")], today: today, now: nine) == "10:41 AM")
        #expect(ReminderWords.chip([.init(day: "2026-12-25", time: "09:00")], today: today, now: nine) == "Fri · 9 AM")
        #expect(
            ReminderWords.chip([.init(day: "2026-12-22", time: "09:00")], today: today, now: nine) == "Tomorrow · 9 AM")
        let two: [ReminderItem.Ping] = [
            .init(day: "2026-12-25", time: "09:00"), .init(day: "2026-12-27", time: "09:00"),
        ]
        #expect(ReminderWords.chip(two, today: today, now: nine) == "Fri · 9 AM +1")
        let rang: [ReminderItem.Ping] = [
            .init(day: today, time: "08:00", sent: true), .init(day: today, time: "18:00"),
        ]
        #expect(ReminderWords.chip(rang, today: today, now: nine) == "6 PM +1")
        #expect(ReminderWords.chip([], today: today, now: nine) == "No day yet")
    }
}

/// The reminder card's pings, counted from its day (spec 012, "The day and its pings"; design A, Tim 2026-12-22).
@MainActor struct ReminderCardPingsTests {
    // Frames A2 and A3: "Pings you that day at 9 AM"; "Pings you a week before · Sun, Mar 21 at 9 AM"; "Pings you the
    // day before · Sat, Mar 27 at 6 PM". Break: the count taken the wrong way round, or the date line dropped.
    @Test func eachPingReadsAsASentenceFromTheDay() {
        let today = "2026-12-21"
        let noah = "2027-03-28"
        #expect(
            ReminderCardPings.line(.init(day: "2026-12-24", time: "09:00"), day: "2026-12-24", today: today)
                == ReminderPingLine(sentence: "Pings you that day at 9 AM"))
        #expect(
            ReminderCardPings.line(.init(day: "2027-03-21", time: "09:00"), day: noah, today: today)
                == ReminderPingLine(sentence: "Pings you a week before", when: "Sun, Mar 21 at 9 AM"))
        #expect(
            ReminderCardPings.line(.init(day: "2027-03-27", time: "18:00"), day: noah, today: today)
                == ReminderPingLine(sentence: "Pings you the day before", when: "Sat, Mar 27 at 6 PM"))
        #expect(
            ReminderCardPings.line(.init(day: "2027-03-23", time: "09:00"), day: noah, today: today).sentence
                == "Pings you 5 days before")
        #expect(
            ReminderCardPings.line(.init(day: today, time: "18:00"), day: today, today: today).sentence
                == "Pings you today at 6 PM")
    }

    // "Changing the day moves the pings with it": Noah's to Sat Apr 3 moves Mar 21 9 AM to Mar 27 9 AM; one that would
    // be in the past is left off. Break: pings left where they were, or a ping in the past kept (the server refuses it).
    @Test func changingTheDayMovesThePings() throws {
        let now = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "10:00")))
        let week = ReminderItem.Ping(day: "2027-03-21", time: "09:00")
        #expect(
            ReminderCardPings.moved([week], from: "2027-03-28", to: "2027-04-03", now: now)
                == [.init(day: "2027-03-27", time: "09:00")])
        let friday = ReminderItem.Ping(day: "2026-12-25", time: "09:00")
        #expect(ReminderCardPings.moved([friday], from: "2026-12-27", to: "2026-12-22", now: now) == [])
    }

    // Tried on today after 9 AM, then moved to Friday, it still pings (from /code-review: each day was counted from the
    // one before it, so a ping past on today was gone for good). Break: no ping on Friday, or two after two moves.
    @Test func aPingPassedOnOneDayIsBackOnTheNext() throws {
        let now = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "10:00")))
        let sent = ReminderItem.Ping(day: "2026-12-20", time: "18:00", sent: true)
        var plan = ReminderCardPlan(day: "2026-12-23", pings: [sent, .init(day: "2026-12-23", time: "09:00")])
        plan.move(to: "2026-12-21", now: now)
        #expect(plan.toCome == [])
        plan.move(to: nil, now: now)
        #expect(plan.toCome == [])
        plan.move(to: "2026-12-25", now: now)
        #expect(plan.toCome == [.init(day: "2026-12-22", time: "18:00"), .init(day: "2026-12-25", time: "09:00")])
        plan.move(to: "2026-12-26", now: now)
        #expect(plan.toCome == [.init(day: "2026-12-23", time: "18:00"), .init(day: "2026-12-26", time: "09:00")])
        #expect(plan.sent == [sent])
    }

    // A ping changed or removed by hand is what later days count from. Break: a removed ping back after a new day.
    @Test func aPingRemovedStaysRemovedOnAnotherDay() throws {
        let now = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "10:00")))
        var plan = ReminderCardPlan(day: "2026-12-23", pings: [.init(day: "2026-12-23", time: "09:00")])
        plan.move(to: "2026-12-24", now: now)
        plan.set([])
        plan.move(to: "2026-12-25", now: now)
        #expect(plan.toCome == [])
        // One with no day yet gets a day, then a ping: another day moves that ping.
        var none = ReminderCardPlan(day: nil, pings: [])
        none.move(to: "2026-12-24", now: now)
        none.set([.init(day: "2026-12-24", time: "09:00")])
        none.move(to: "2026-12-25", now: now)
        #expect(none.toCome == [.init(day: "2026-12-25", time: "09:00")])
        // One already sent shows as a new ping on another day: removed there, it stays removed after going back.
        let sent = ReminderItem.Ping(day: "2026-12-20", time: "18:00", sent: true)
        var rang = ReminderCardPlan(day: "2026-12-23", pings: [sent])
        rang.move(to: "2026-12-25", now: now)
        rang.set([])
        rang.move(to: "2026-12-23", now: now)
        rang.set([.init(day: "2026-12-23", time: "09:00")])
        rang.move(to: "2026-12-25", now: now)
        #expect(rang.toCome == [.init(day: "2026-12-25", time: "09:00")])
    }

    // A4: the tray opens on how early the ping is; a choice gives that many days back from the day; "A week before" on
    // a reminder 3 days away is gone. Break: a choice counted from today, or a day in the past offered.
    @Test func howEarlyCountsBackFromTheDay() {
        let noah = "2027-03-28"
        #expect(ReminderCardPings.howEarly(.init(day: "2027-03-27", time: "18:00"), day: noah) == .dayBefore)
        #expect(ReminderCardPings.howEarly(.init(day: "2027-03-23", time: "09:00"), day: noah) == .pickADay)
        #expect(ReminderCardPings.pingDay(.weekBefore, day: noah, picked: noah) == "2027-03-21")
        #expect(ReminderCardPings.gone(day: "2026-12-24", today: "2026-12-21") == [.weekBefore])
    }

    // "A new ping starts on That day at 9 AM, or an hour from now once that has passed today." Break: a 9 AM gone by
    // offered, which the server refuses.
    @Test func aNewPingIsNineOrAnHourFromNow() throws {
        let early = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "08:00")))
        let late = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "10:41")))
        #expect(ReminderCardPings.new(day: "2026-12-21", now: early) == .init(day: "2026-12-21", time: "09:00"))
        #expect(ReminderCardPings.new(day: "2026-12-21", now: late) == .init(day: "2026-12-21", time: "11:41"))
        #expect(ReminderCardPings.new(day: "2026-12-24", now: late) == .init(day: "2026-12-24", time: "09:00"))
        // At 11:30 PM, an hour from now is tomorrow: the ping stays on its day (from /code-review).
        let night = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "23:30")))
        #expect(ReminderCardPings.new(day: "2026-12-21", now: night) == .init(day: "2026-12-21", time: "23:59"))
    }

    // Pick a day offers the 7 days up to the reminder's day, never before today, and today for a day gone by (from
    // /code-review: an empty choice left a past-day ping stuck). Break: a day after the reminder's, or none at all.
    @Test func pickADayOffersTheWeekUpToTheDay() {
        #expect(
            ReminderCardPings.pickable(day: "2027-03-28", today: "2026-12-21", picked: "2027-03-28")
                == (22...28).map { "2027-03-\($0)" })
        #expect(
            ReminderCardPings.pickable(day: "2026-12-23", today: "2026-12-21", picked: "2026-12-23")
                == ["2026-12-21", "2026-12-22", "2026-12-23"])
        #expect(
            ReminderCardPings.pickable(day: "2026-12-18", today: "2026-12-21", picked: "2026-12-18") == ["2026-12-21"])
        #expect(
            ReminderCardPings.pickable(day: "2027-03-28", today: "2026-12-21", picked: "2027-03-18").first
                == "2027-03-18")
    }
}
