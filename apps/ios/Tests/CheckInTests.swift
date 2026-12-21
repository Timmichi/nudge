import Foundation
import Testing

@testable import Nudge

/// The check-in's answers before Submit (main spec F7, "Settling a day"; F4, "What happens to the promised thing"),
/// with the server stood in for at `CheckInSource`.
@MainActor struct CheckInTests {
    /// Stands in for the server: the days it has waiting (nil: the read fails), and what Submit comes to.
    @MainActor final class Server: CheckInSource {
        var days: [CheckInDay]?
        var answer: CheckInSubmitted
        private(set) var sent: [[CheckInStore.Sent]] = []
        /// Holds this many next reads' answers until each in `held` is resumed, as a slow network would.
        var holdReads = 0
        private(set) var held: [CheckedContinuation<Void, Never>] = []

        init(_ days: [CheckInDay], answer: CheckInSubmitted = .settled) {
            self.days = days
            self.answer = answer
        }

        func waiting() async -> [CheckInDay]? {
            let answer = days
            if holdReads > 0 {
                holdReads -= 1
                await withCheckedContinuation { held.append($0) }
            }
            return answer
        }

        func answer(_ tap: CheckInTap) async -> CheckInTapped { .failed }

        func submit(actionId: String, answers: [CheckInStore.Sent]) async -> CheckInSubmitted {
            sent.append(answers)
            return answer
        }
    }

    private static let closes = Date(timeIntervalSince1970: 1_800_000_000)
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
        #expect(!store.failed)
    }

    // Break: a read that left before Submit settled the days, coming back after and showing them again, unanswered
    // (from CodeRabbit).
    @Test func aReadOvertakenBySubmitIsDropped() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        server.holdReads = 1
        let reading = Task { await store.read() }
        while server.held.isEmpty { await Task.yield() }
        #expect(await store.submit() != nil)
        server.held[0].resume()
        await reading.value
        #expect(store.days.isEmpty)
    }

    // Break: a day that closed while you answered making every retry fail the same way, or an open sheet left empty
    // when nothing waits any more (/code-review).
    @Test func aFailedSubmitReadsAgainAndKeepsWhatStillWaits() async {
        let callLeo = CheckInRow(
            day: "2026-12-15", bubbleId: "b4", friendId: "leo", title: "Call Leo", kind: .promise,
            answers: [.yes, .no], needsAnswer: true)
        let tuesday = CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [callLeo])
        let server = Server([Self.monday, tuesday], answer: .failed)
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        store.pick(.yes, for: callLeo)
        server.days = [tuesday]
        #expect(await store.submit() == nil)
        #expect(store.failed)
        #expect(store.days.map(\.day) == ["2026-12-15"])
        #expect(store.answers == [callLeo.id: .yes])
        server.days = []
        await store.read()
        #expect(!store.shown)
    }

    // Break: opening the app with nothing waiting leaving the sheet to pop open on some later read (/code-review).
    @Test func theReadAfterOpeningDecidesEvenWhenNothingWaits() async {
        let server = Server([])
        let store = await store(server)
        server.days = [Self.monday]
        await store.read()
        #expect(!store.shown)
    }

    // Break: an older read coming back after a newer one, dropping the day the newer one added and its answers
    // (from CodeRabbit).
    @Test func anOlderReadDoesntUndoANewerOne() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.holdReads = 1
        let older = Task { await store.read() }
        while server.held.isEmpty { await Task.yield() }
        let callLeo = CheckInRow(
            day: "2026-12-15", bubbleId: "b4", friendId: "leo", title: "Call Leo", kind: .promise,
            answers: [.yes, .no], needsAnswer: true)
        server.days = [Self.monday, CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [callLeo])]
        await store.read()
        store.pick(.yes, for: callLeo)
        server.held[0].resume()
        await older.value
        #expect(store.days.count == 2)
        #expect(store.answers[callLeo.id] == .yes)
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

    // Break: after "no longer waiting", what still waits loaded by a newer read that lands after Submit, but the sheet
    // left closed (from CodeRabbit).
    @Test func noLongerWaitingOpensWhatStillWaitsWhicheverReadBringsIt() async {
        let server = Server([Self.monday], answer: .reload)
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        let callLeo = CheckInRow(
            day: "2026-12-15", bubbleId: "b4", friendId: "leo", title: "Call Leo", kind: .promise,
            answers: [.yes, .no], needsAnswer: true)
        server.days = [CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [callLeo])]
        server.holdReads = 2
        let submitting = Task { await store.submit() }
        while server.held.isEmpty { await Task.yield() }
        let newer = Task { await store.read() }
        while server.held.count < 2 { await Task.yield() }
        server.held[0].resume()
        _ = await submitting.value
        server.held[1].resume()
        await newer.value
        #expect(store.days.count == 1)
        #expect(store.shown)
    }

    // Break: after "no longer waiting", a read that fails putting the settled days back, asking for answers again
    // (from CodeRabbit).
    @Test func noLongerWaitingWithAFailedReadShowsNothing() async {
        let server = Server([Self.monday], answer: .reload)
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        server.days = nil
        #expect(await store.submit() == nil)
        #expect(store.days.isEmpty)
        #expect(!store.shown)
    }
}
