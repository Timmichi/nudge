import Foundation
import Testing

@testable import Nudge

/// The check-in's answers before Submit (main spec F7, "Settling a day"; F4, "What happens to the promised thing"),
/// with the server stood in for at `CheckInSource`.
@MainActor struct CheckInTests {
    /// Stands in for the server: the days it has waiting, and what Submit comes to.
    @MainActor final class Server: CheckInSource {
        var days: [CheckInDay]
        var answer: CheckInSubmitted
        private(set) var sent: [[CheckInStore.Sent]] = []

        init(_ days: [CheckInDay], answer: CheckInSubmitted = .settled) {
            self.days = days
            self.answer = answer
        }

        func waiting() async -> [CheckInDay]? { days }

        func submit(actionId: String, answers: [CheckInStore.Sent]) async -> CheckInSubmitted {
            sent.append(answers)
            return answer
        }
    }

    /// Monday Dec 14's check-in closes at 8:40 PM that evening, on this phone's clock.
    private static let closes = at(14, 20, 40)
    private static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private static let callPriya = CheckInRow(
        day: "2026-12-14", bubbleId: "b1", friendId: "priya", title: "Call Priya", kind: .promise,
        answers: [.yes, .no], needsAnswer: true)
    private static let textNoah = CheckInRow(
        day: "2026-12-14", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
        answers: [.yes, .moveToToday],
        needsAnswer: true)
    private static let run = CheckInRow(
        day: "2026-12-14", bubbleId: "b3", friendId: nil, title: "Go for a run", kind: .promise, answers: [.yes, .no],
        needsAnswer: false)
    private static let monday = CheckInDay(day: "2026-12-14", closesAt: closes, rows: [callPriya, textNoah, run])

    private func store(_ server: Server) async -> CheckInStore {
        let store = CheckInStore(source: server)
        await store.read()
        return store
    }

    // Break: the sheet not opening by itself on the first open, or opening again on every read (after each answer).
    @Test func opensByItselfOnceAnOpen() async {
        let store = await store(Server([Self.monday]))
        #expect(store.shown)
        store.shown = false
        await store.read()
        #expect(!store.shown)
        store.opensOnNextRead = true
        await store.read()
        #expect(store.shown)
    }

    // Break: Submit going with a row unanswered, or waiting on a promise to yourself, which may be left blank.
    @Test func submitWaitsForEveryRowButAPromiseToYourself() async {
        let store = await store(Server([Self.monday]))
        #expect(store.left == 2)
        #expect(!store.canSubmit)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.moveToToday, for: Self.textNoah)
        #expect(store.left == 0)
        #expect(store.canSubmit)
    }

    // Break: a No on a promise not asking "Still want to…?", or asking with nothing picked, so Submit stays off.
    @Test func aNoOnAPromiseAsksWithSkipPicked() async {
        let store = await store(Server([Self.monday]))
        store.pick(.no, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        #expect(store.stillWant[Self.callPriya.id] == .skip)
        #expect(store.canSubmit)
        // Pick a new day waits for its day.
        store.stillWant[Self.callPriya.id] = .pickNewDay(nil)
        #expect(!store.canSubmit)
        store.stillWant[Self.callPriya.id] = .pickNewDay("2026-12-17")
        #expect(store.canSubmit)
        // Changing the No to a Yes drops the question.
        store.pick(.yes, for: Self.callPriya)
        #expect(store.stillWant[Self.callPriya.id] == nil)
    }

    // Break: one rhythm nudge waiting on two days answered as one row (from /code-review).
    @Test func theSameBubbleOnTwoDaysIsTwoRows() async {
        let tuesday = CheckInRow(
            day: "2026-12-15", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
            answers: [.yes, .moveToToday], needsAnswer: true)
        let store = await store(
            Server([Self.monday, CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [tuesday])]))
        store.pick(.yes, for: Self.textNoah)
        #expect(store.answers[tuesday.id] == nil)
        #expect(store.left == 2)
    }

    // Break: Submit sending the question under a No that was changed to Yes, or losing your answers when it fails.
    @Test func submitSendsTheAnswersAndKeepsThemWhenItFails() async {
        let server = Server([Self.monday], answer: .failed)
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        store.stillWant[Self.callPriya.id] = .friendCancelled
        store.pick(.yes, for: Self.textNoah)
        #expect(await store.submit() == nil)
        #expect(store.failed)
        #expect(store.answers.count == 2)

        server.answer = .settled
        let sent = await store.submit()
        #expect(
            sent == [
                .init(day: "2026-12-14", bubbleId: "b1", friendId: "priya", answer: .no, stillWant: .friendCancelled),
                .init(day: "2026-12-14", bubbleId: "b2", friendId: "noah", answer: .yes, stillWant: nil),
            ])
        #expect(store.days.isEmpty)
        #expect(pill(store, Self.closes) == nil)
    }

    // Break: a Submit whose answers no longer wait (a resend after a lost answer, or the check-in closed by itself)
    // shown as failed, with the old answers kept (specs/008-stars-streak, "The API": 409 not_waiting).
    @Test func submitNoLongerWaitingReloadsInsteadOfFailing() async {
        let server = Server([Self.monday], answer: .reload)
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        server.days = []
        #expect(await store.submit() == nil)
        #expect(!store.failed)
        #expect(store.answers.isEmpty)
        #expect(store.days.isEmpty)
        #expect(!store.shown)
    }

    // Break: the pill not naming the day that counts as missed, not counting down in the last hour, or still counting
    // once the time has passed (main spec F7, the pill's wording 2026-12-15: "2 to settle · Monday counts as missed at
    // 8:40 PM", "… in 42 min").
    @Test func thePillNamesTheDayAndCountsDownInTheLastHour() async {
        let store = await store(Server([Self.monday]))
        let at = CheckInStore.time(Self.closes)
        #expect(
            pill(store, Self.closes.addingTimeInterval(-3 * 3600))
                == "3 to settle · Monday counts as missed at \(at)")
        #expect(
            pill(store, Self.closes.addingTimeInterval(-42 * 60))
                == "3 to settle · Monday counts as missed in 42 min")
        #expect(pill(store, Self.closes.addingTimeInterval(60)) == "3 to settle · Monday counts as missed now")
    }

    // Break: the pill not saying the streak is at stake when the server says that day would end it (main spec F7:
    // "Settle by 8:40 PM to keep your 12-day streak").
    @Test func thePillSaysWhenTheStreakIsAtStake() async {
        var monday = Self.monday
        monday.streakAtRisk = true
        monday.streak = 12
        let store = await store(Server([monday]))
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
        let store = await store(Server([CheckInDay(day: "2026-12-14", closesAt: closes, rows: Self.monday.rows)]))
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
        let store = await store(Server([monday]))
        let time = CheckInStore.time(closes)
        #expect(pill(store, Self.at(14, 15, 5)) == "Settle by tomorrow \(time) to keep your 12-day streak")
    }

    /// The pill's words with its no-break spaces and hyphen as plain ones, to compare with the spec's.
    private func pill(_ store: CheckInStore, _ now: Date) -> String? {
        store.pillWords(now: now)?.replacing("\u{A0}", with: " ").replacing("\u{2011}", with: "-")
    }
}
