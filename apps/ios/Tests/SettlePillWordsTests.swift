import Foundation
import Testing

@testable import Nudge

/// The "to settle" pill's words (main spec F7, "Settling a day"; Tim's wording 2026-12-15), from the days waiting.
@MainActor struct SettlePillWordsTests {
    private typealias Server = CheckInTests.Server

    /// Monday Dec 14's check-in closes at 8:40 PM that evening, on this phone's clock.
    private static let closes = at(14, 20, 40)
    private static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private static let rows = ["Call Priya", "Text Noah", "Go for a run"].enumerated().map { i, title in
        CheckInRow(
            day: "2026-12-14", bubbleId: "b\(i)", friendId: nil, title: title, kind: .promise, answers: [.yes, .no],
            needsAnswer: true)
    }
    private static let monday = CheckInDay(day: "2026-12-14", closesAt: closes, rows: rows)

    private func store(_ days: [CheckInDay]) async -> CheckInStore {
        let store = CheckInStore(source: Server(days))
        await store.read()
        return store
    }

    // Break: a pill left showing with nothing waiting.
    @Test func noPillWithNothingWaiting() async {
        #expect(pill(await store([]), Self.closes) == nil)
    }

    // Break: the pill not naming the day that counts as missed, not counting down for the whole last hour, saying "now"
    // with seconds still left, or still counting once the time has passed (main spec F7, the pill's wording
    // 2026-12-15: "2 to settle · Monday counts as missed at 8:40 PM", "… in 42 min").
    @Test func thePillNamesTheDayAndCountsDownInTheLastHour() async {
        let store = await store([Self.monday])
        let at = CheckInStore.time(Self.closes)
        #expect(
            pill(store, Self.closes.addingTimeInterval(-3 * 3600))
                == "3 to settle · Monday counts as missed at \(at)")
        #expect(
            pill(store, Self.closes.addingTimeInterval(-42 * 60))
                == "3 to settle · Monday counts as missed in 42 min")
        #expect(
            pill(store, Self.closes.addingTimeInterval(-59 * 60 - 30))
                == "3 to settle · Monday counts as missed in 59 min")
        #expect(pill(store, Self.closes.addingTimeInterval(-30)) == "3 to settle · Monday counts as missed in 1 min")
        #expect(pill(store, Self.closes.addingTimeInterval(60)) == "3 to settle · Monday counts as missed now")
    }

    // Break: a day with only rows you can leave (a nudge made after it began) called missed, when leaving them makes it
    // quiet (main spec F7: "those can be left unanswered at no cost"); or such a day closing first hiding the one that
    // can be.
    @Test func aDayThatCantBeMissedIsntCalledMissed() async {
        let run = CheckInRow(
            day: "2026-12-13", bubbleId: "b9", friendId: "noah", title: "Text Noah", kind: .rhythm,
            answers: [.yes, .moveToToday],
            needsAnswer: false)
        let sunday = CheckInDay(day: "2026-12-13", closesAt: Self.closes.addingTimeInterval(-3600), rows: [run])
        let time = CheckInStore.time(sunday.closesAt)
        #expect(pill(await store([sunday]), Self.at(14, 15, 5)) == "1 to settle · closes at \(time)")
        #expect(
            pill(await store([sunday, Self.monday]), Self.at(14, 15, 5))
                == "4 to settle · Monday counts as missed at \(CheckInStore.time(Self.closes))")
    }

    // Break: the pill not saying the streak is at stake when the server says that day would end it (main spec F7:
    // "Settle by 8:40 PM to keep your 12-day streak").
    @Test func thePillSaysWhenTheStreakIsAtStake() async {
        var monday = Self.monday
        monday.streakAtRisk = true
        monday.streak = 12
        let store = await store([monday])
        let at = CheckInStore.time(Self.closes)
        #expect(
            pill(store, Self.closes.addingTimeInterval(-3 * 3600))
                == "Settle by \(at) to keep your 12-day streak")
        #expect(
            pill(store, Self.closes.addingTimeInterval(-42 * 60))
                == "Settle in 42 min to keep your 12-day streak")
    }

    // Break: a closing time after midnight read as if it were this evening ("at 3:05 AM" when it's tomorrow's)
    // (main spec F7, the pill's wording: "… tomorrow at 3:05 AM"; further out, the weekday).
    @Test func thePillSaysTheDayWhenItClosesAfterToday() async {
        let closes = Self.at(15, 3, 5)
        let store = await store([CheckInDay(day: "2026-12-14", closesAt: closes, rows: Self.monday.rows)])
        let time = CheckInStore.time(closes)
        #expect(pill(store, Self.at(14, 15, 5)) == "3 to settle · Monday counts as missed tomorrow at \(time)")
        #expect(pill(store, Self.at(13, 15, 5)) == "3 to settle · Monday counts as missed Tuesday at \(time)")
        #expect(pill(store, Self.at(15, 2, 23)) == "3 to settle · Monday counts as missed in 42 min")
    }

    // Break: the streak's wording leaving out the day when it closes after midnight (main spec F7: "Settle by
    // tomorrow 3:05 AM to keep your 12-day streak").
    @Test func theStreakPillSaysTheDayWhenItClosesAfterToday() async {
        let closes = Self.at(15, 3, 5)
        var monday = CheckInDay(day: "2026-12-14", closesAt: closes, rows: Self.monday.rows)
        monday.streakAtRisk = true
        monday.streak = 12
        let store = await store([monday])
        let time = CheckInStore.time(closes)
        #expect(pill(store, Self.at(14, 15, 5)) == "Settle by tomorrow \(time) to keep your 12-day streak")
    }

    /// The pill's words with its no-break spaces and hyphen as plain ones, to compare with the spec's.
    private func pill(_ store: CheckInStore, _ now: Date) -> String? {
        store.pillWords(now: now)?.replacing("\u{A0}", with: " ").replacing("\u{2011}", with: "-")
    }
}
