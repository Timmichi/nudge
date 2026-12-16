import Foundation
import Testing

@testable import Nudge

/// The check-in sheet's note under its title: by when, and which day counts as missed (main spec F7, "Settling a day").
@MainActor struct CheckInNoteTests {
    private static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private static func row(_ day: String, needsAnswer: Bool) -> CheckInRow {
        CheckInRow(
            day: day, bubbleId: "b-\(day)", friendId: nil, title: "Call Priya", kind: .promise, answers: [.yes, .no],
            needsAnswer: needsAnswer)
    }
    private static let monday = CheckInDay(
        day: "2026-12-14", closesAt: at(14, 20, 40), rows: [row("2026-12-14", needsAnswer: true)])

    private func store(_ days: [CheckInDay]) async -> CheckInStore {
        let store = CheckInStore(source: CheckInTests.Server(days))
        await store.read()
        return store
    }

    // Break: the note after days away going back to the longer words, or not naming the day that counts as missed
    // (main spec F7, Tim 2026-12-15: "Answer by 8:40 PM, or Monday counts as missed.").
    @Test func afterDaysAwayItIsOnlyTheDeadline() async {
        let tuesday = CheckInDay(
            day: "2026-12-15", closesAt: Self.at(15, 21, 0), rows: [Self.row("2026-12-15", needsAnswer: true)])
        let store = await store([Self.monday, tuesday])
        #expect(
            store.noteWords(severalDays: true, now: Self.at(14, 15, 5))
                == "Answer by \(CheckInStore.time(Self.monday.closesAt)), or Monday counts as missed.")
    }

    // Break: a closing time after midnight read as tonight's (main spec F7: "tomorrow 3:05 AM", as the pill says).
    @Test func aClosingTimeAfterTodaySaysItsDay() async {
        let closes = Self.at(15, 3, 5)
        let store = await store([CheckInDay(day: "2026-12-14", closesAt: closes, rows: Self.monday.rows)])
        #expect(
            store.noteWords(severalDays: false, now: Self.at(14, 15, 5))
                == "Nothing counts until you submit. Answer by tomorrow \(CheckInStore.time(closes)), or Monday counts as missed."
        )
    }

    // Break: a day with only a promise to yourself called missed, though leaving it costs nothing (main spec F7).
    @Test func aDayThatCantBeMissedJustCloses() async {
        let sunday = CheckInDay(
            day: "2026-12-13", closesAt: Self.monday.closesAt, rows: [Self.row("2026-12-13", needsAnswer: false)])
        let store = await store([sunday])
        #expect(
            store.noteWords(severalDays: false, now: Self.at(14, 15, 5))
                == "Nothing counts until you submit. It closes at \(CheckInStore.time(sunday.closesAt)).")
    }
}
