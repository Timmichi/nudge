import Foundation
import Testing

@testable import Nudge

/// The check-in's answers, each saved on its tap (main spec F7, "Settling a day"; specs/008-stars-streak, "Each tap
/// counts"; F4, "What happens to the promised thing"), with the server stood in for at `CheckInSource`.
@MainActor struct CheckInTests {
    /// Stands in for the server: the days it has waiting (nil: the read fails), and what each tap comes to (a saved
    /// tap pays 80 stars on a Yes).
    @MainActor final class Server: CheckInSource {
        var days: [CheckInDay]?
        /// What the next taps come to: saved unless set.
        var tapsCome: CheckInTapped?
        var closes: [String] = []
        private(set) var taps: [CheckInTap] = []
        /// Holds this many next reads' answers until each in `held` is resumed, as a slow network would.
        var holdReads = 0
        private(set) var held: [CheckedContinuation<Void, Never>] = []
        /// Holds the next tap's answer the same way.
        var holdTaps = 0
        private(set) var heldTaps: [CheckedContinuation<Void, Never>] = []
        private var stars = 45

        init(_ days: [CheckInDay]) { self.days = days }

        /// The answers saved so far, by row: a read lists them, as the server's does.
        private(set) var answered: [String: CheckInGiven] = [:]

        func waiting() async -> [CheckInDay]? {
            let answer = days?.map { day in
                var day = day
                day.rows = day.rows.map { row in
                    var row = row
                    row.given = answered[row.id] ?? row.given
                    return row
                }
                return day
            }
            if holdReads > 0 {
                holdReads -= 1
                await withCheckedContinuation { held.append($0) }
            }
            return answer
        }

        func answer(_ tap: CheckInTap) async -> CheckInTapped {
            taps.append(tap)
            if holdTaps > 0 {
                holdTaps -= 1
                await withCheckedContinuation { heldTaps.append($0) }
            }
            if let tapsCome { return tapsCome }
            let paid = tap.answer == .yes ? 80 : 0
            stars += paid - (answered[tap.row.id]?.stars ?? 0)
            let given = CheckInGiven(answer: tap.answer, then: tap.then, stars: paid)
            answered[tap.row.id] = given
            return .saved(given, stars: StarsNow(total: stars, week: stars), closed: closes)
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

    // "A tap counts at once." Break: a tap kept on the phone until a Submit, or the row's line not saying what
    // happened.
    @Test func aTapSavesAtOnce() async {
        let server = Server([Self.monday])
        let store = await store(server)
        #expect(store.left == 3)
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(server.taps.map(\.answer) == [.yes])
        #expect(store.given[Self.callPriya.id] == CheckInGiven(answer: .yes, then: nil, stars: 80))
        #expect(store.left == 2)
        #expect(store.anySaved && !store.allAnswered)
        store.pick(.moveToToday, for: Self.textNoah)
        store.pick(.yes, for: Self.run)
        await store.finishTaps()
        #expect(store.allAnswered)
    }

    // The stars chip moves on the tap (Tim, 2026-12-20, "as drawn (45 → 125)"). Break: Today's chip waiting for the
    // sheet to close.
    @Test func theStarsChipMovesOnTheTap() async {
        let today = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: "{}"),
                accessToken: { realToken }))
        let store = await store(Server([Self.monday]))
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(today.starTotal == 125)
    }

    // Main spec F4 and the board's `Sheet/check-in · after a No`: a No asks "Still want to…?" with Skip lit (the
    // plain No); a pick that needs a day saves when the day is tapped; Yes closes the question. Break: a day-less
    // pick sent, or the question left after a Yes.
    @Test func aNoAsksWithSkipLitAndEachPickSavesOnItsTap() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.shownThen(Self.callPriya) == .skip)
        store.pick(then: .pickNewDay(nil), for: Self.callPriya)
        #expect(store.shownThen(Self.callPriya) == .pickNewDay(nil))
        #expect(server.taps.count == 1)
        store.pick(then: .pickNewDay("2026-12-17"), for: Self.callPriya)
        await store.finishTaps()
        #expect(server.taps.last?.then == .pickNewDay("2026-12-17"))
        #expect(store.shownThen(Self.callPriya) == .pickNewDay("2026-12-17"))
        // Skip goes back to the plain No.
        store.pick(then: .skip, for: Self.callPriya)
        await store.finishTaps()
        #expect(server.taps.last.map { [$0.answer] + [$0.then == nil ? .yes : .no] } == [.no, .yes])
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.shownThen(Self.callPriya) == nil)
        #expect(server.taps.count == 4)
    }

    // Break: one rhythm nudge waiting on two days answered as one row (from /code-review).
    @Test func theSameBubbleOnTwoDaysIsTwoRows() async {
        let tuesday = CheckInRow(
            day: "2026-12-15", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
            answers: [.yes, .moveToToday], needsAnswer: true)
        let store = await store(
            Server([Self.monday, CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [tuesday])]))
        store.pick(.yes, for: Self.textNoah)
        await store.finishTaps()
        #expect(store.given[tuesday.id] == nil)
        #expect(store.left == 3)
    }

    // "A tap that can't save puts the pick back … Couldn't save · Try again"; "the same answer sent twice counts
    // once". Break: a failed pick left showing as saved, or Try again sending a new tap that could count twice.
    @Test func aTapThatCantSavePutsThePickBackAndTryAgainSendsItAgain() async {
        let server = Server([Self.monday])
        server.tapsCome = .failed
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.shownAnswer(Self.callPriya) == nil)
        #expect(store.couldntSave[Self.callPriya.id] != nil)
        server.tapsCome = nil
        store.retry(Self.callPriya)
        await store.finishTaps()
        #expect(server.taps.count == 2 && server.taps[0].actionId == server.taps[1].actionId)
        #expect(store.shownAnswer(Self.callPriya) == .yes)
        #expect(store.couldntSave.isEmpty)
    }

    // "Two taps quickly": the second goes after the first, so the row ends on it. Break: answers racing, the first
    // landing last.
    @Test func twoQuickTapsEndOnTheSecond() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.holdTaps = 1
        store.pick(.yes, for: Self.callPriya)
        store.pick(.no, for: Self.callPriya)
        #expect(store.shownAnswer(Self.callPriya) == .no)
        while server.heldTaps.isEmpty { await Task.yield() }
        server.heldTaps[0].resume()
        await store.finishTaps()
        #expect(server.taps.map(\.answer) == [.yes, .no])
        #expect(store.given[Self.callPriya.id]?.answer == .no)
    }

    // Board `Sheet/check-in · can't count`: a day that closed meanwhile goes quiet, and the footer is Back to Today.
    // Break: its rows still tappable, or the sheet stuck on Finish later.
    @Test func aDayThatClosedMeanwhileGoesQuiet() async {
        let server = Server([Self.monday])
        server.tapsCome = .notWaiting
        let store = await store(server)
        server.days = []
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.closedDays == ["2026-12-14"])
        #expect(store.rows.count == 3)
        // Back to Today, but not "All answered": its rows settled unanswered (/code-review).
        #expect(store.done && !store.allAnswered)
        #expect(store.pillWords(now: Self.closes.addingTimeInterval(-7200)) == nil)
        store.pick(.yes, for: Self.textNoah)
        await store.finishTaps()
        #expect(server.taps.count == 1)
    }

    // Main spec F4: tapping the lit No again changes nothing. Break: it going back to the plain No, which deletes the
    // make-up promise picked under it (/code-review).
    @Test func tappingTheLitNoAgainKeepsWhatsPickedUnderIt() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        store.pick(then: .pickNewDay("2026-12-17"), for: Self.callPriya)
        store.pick(.no, for: Self.callPriya)
        await store.finishTaps()
        #expect(server.taps.count == 2)
        #expect(store.shownThen(Self.callPriya) == .pickNewDay("2026-12-17"))
    }

    // A row answered elsewhere (another phone) stops waiting; a tap on it here gets "not waiting". Break: the sheet
    // keeping the row, so every tap on it fails without a word (/code-review).
    @Test func aRowAnsweredElsewhereLeavesOnTheNextTap() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.days = [CheckInDay(day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.run])]
        server.tapsCome = .notWaiting
        store.pick(.yes, for: Self.textNoah)
        await store.finishTaps()
        #expect(store.rows.map(\.id) == [Self.callPriya.id, Self.run.id])
        #expect(store.closedDays.isEmpty)
    }

    // "Not waiting" and then the read fails too (the network dropped): the row says Couldn't save · Try again. Break:
    // the row left looking untapped with nothing said (Claude's review on #645).
    @Test func aRefusedTapWhoseReadFailsOffersTryAgain() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.tapsCome = .notWaiting
        server.days = nil
        store.pick(.yes, for: Self.textNoah)
        await store.finishTaps()
        #expect(store.couldntSave[Self.textNoah.id] != nil)
    }

    // A Yes on Basketball with Sam takes his rhythm nudge away; changing it to No brings it back. Break: the nudge
    // staying gone, so the sheet says all answered while it waits (/code-review).
    @Test func changingAnAnswerBringsBackARowItTookAway() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        server.days = [CheckInDay(day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.run])]
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.rows.count == 2)
        server.closes = []
        server.days = [Self.monday]
        store.pick(.no, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.rows.map(\.id) == [Self.callPriya.id, Self.run.id, Self.textNoah.id])
        #expect(store.given[Self.callPriya.id]?.answer == .no)
        #expect(!store.done)
    }

    // A day all answered stays listed until it settles. Break: coming back to the app popping open a check-in with
    // nothing left to answer (/code-review).
    @Test func aDayAllAnsweredDoesntOpenTheSheetByItself() async {
        let server = Server([Self.monday])
        let store = await store(server)
        for row in Self.monday.rows { store.pick(.yes, for: row) }
        await store.finishTaps()
        store.shown = false
        store.opensOnNextRead = true
        await store.read()
        #expect(!store.shown)
    }

    // Board `Sheet/check-in · reopened`: Settle opens the sheet with the answers given. Break: an answered row shown
    // unanswered, or counted in the pill.
    @Test func openingItAgainShowsTheAnswersGiven() async {
        var kept = Self.callPriya
        kept.given = CheckInGiven(answer: .yes, then: nil, stars: 80)
        let store = await store(
            Server([CheckInDay(day: "2026-12-14", closesAt: Self.closes, rows: [kept, Self.textNoah])]))
        #expect(store.shownAnswer(kept) == .yes)
        #expect(store.left == 1)
        #expect(!store.allAnswered)
        #expect(store.pillWords(now: Self.closes.addingTimeInterval(-7200))?.hasPrefix("1 to settle") == true)
    }

    // A kept promise renews Sam's rhythm, so his rhythm nudge on the same day stops waiting. Break: a row left on the
    // sheet that can't be answered any more.
    @Test func aRowTheTapTookAwayLeaves() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.rows.map(\.id) == [Self.callPriya.id, Self.run.id])
    }

    // "The sheet never closes by itself"; Back to Today closes it, and Today reads again. Break: Back to Today
    // sending anything, or leaving the sheet up.
    @Test func backToTodayClosesTheSheet() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.finishTaps()
        #expect(store.shown)
        #expect(await store.submit() == nil)
        #expect(!store.shown && !store.failed)
        #expect(server.taps.count == 1)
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
        await store.finishTaps()
        server.held[0].resume()
        await older.value
        #expect(store.days.count == 2)
        #expect(store.given[callLeo.id]?.answer == .yes)
    }
}
