import Foundation
import Testing

@testable import Nudge

/// The check-in's answers, picked with a tap and saved with Save (main spec F7, "Settling a day";
/// specs/008-stars-streak, "Answers count on Save"; F4, "What happens to the promised thing"), with the server stood in
/// for at `CheckInSource`.
@MainActor struct CheckInTests {
    /// Stands in for the server: the days it has waiting (nil: the read fails), and what each answer sent comes to (a
    /// saved one pays 80 stars on a Yes).
    @MainActor final class Server: CheckInSource {
        var days: [CheckInDay]?
        /// What the next answers come to: saved unless set.
        var tapsCome: CheckInTapped?
        /// Rows whose answers come to `tapsCome` (nil: every row's).
        var onlyFor: Set<String>?
        var closes: [String] = []
        /// What each day comes to now, on a tap's answer and on a read (the server works it out).
        var standing = CheckInStanding.open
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
                day.standing = standing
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
            if let tapsCome, onlyFor?.contains(tap.row.id) ?? true { return tapsCome }
            let paid = tap.answer == .yes ? 80 : 0
            stars += paid - (answered[tap.row.id]?.stars ?? 0)
            let given = CheckInGiven(answer: tap.answer, then: tap.then, stars: paid)
            answered[tap.row.id] = given
            return .saved(given, stars: StarsNow(total: stars, week: stars), closed: closes, standing: standing)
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

    private static func day(_ rows: [CheckInRow]) -> CheckInDay {
        CheckInDay(day: "2026-12-14", closesAt: closes, rows: rows)
    }

    private static func nudge(_ id: String, _ title: String, _ kind: CheckInRow.Kind) -> CheckInRow {
        CheckInRow(
            day: "2026-12-14", bubbleId: id, friendId: "noah", title: title, kind: kind, answers: [.yes, .skip],
            needsAnswer: true)
    }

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

    // "A tap only picks" and "Save saves every row picked, and the rows not picked wait" (Tim, 2026-12-24). Break: an
    // answer sent on its tap, a pick lost or unsaved after Save, or Save needing every row.
    @Test func aTapOnlyPicksAndSaveSavesWhatsPicked() async {
        let server = Server([Self.monday])
        let store = await store(server)
        #expect(!store.canSave)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.moveToToday, for: Self.textNoah)
        await store.finishSaving()
        #expect(server.taps.isEmpty && store.given.isEmpty)
        #expect(store.shownAnswer(Self.callPriya) == .yes)
        #expect(store.left == 3 && store.canSave && !store.allPicksSaved)
        await store.saveNow()
        #expect(store.given[Self.callPriya.id] == CheckInGiven(answer: .yes, then: nil, stars: 80))
        #expect(store.given[Self.textNoah.id]?.answer == .moveToToday)
        #expect(store.picks.isEmpty && store.allPicksSaved)
        #expect(store.left == 1 && !store.done)
        store.pick(.yes, for: Self.run)
        #expect(!store.done)
        await store.saveNow()
        #expect(store.done && store.allAnswered)
    }

    // "Picks not saved yet are still picked when it opens again." Break: Finish later, or the read of Today it makes,
    // dropping them, or the pill counting them as settled.
    @Test func finishLaterKeepsWhatsPicked() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.shown = false
        await store.read()
        #expect(store.shownAnswer(Self.callPriya) == .yes)
        #expect(store.pillWords(now: Self.closes.addingTimeInterval(-7200))?.hasPrefix("3 to settle") == true)
        await store.saveNow()
        #expect(server.taps.map(\.row.id) == [Self.callPriya.id])
    }

    // "While a save is on its way … taps on it do nothing." Break: a pick changed mid-save, so the row shows an answer
    // that isn't the one saved; or a second Save sending it twice.
    @Test func tapsDoNothingWhileItSaves() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.holdTaps = 1
        store.pick(.yes, for: Self.callPriya)
        store.save()
        while server.heldTaps.isEmpty { await Task.yield() }
        #expect(store.isSaving)
        store.pick(.no, for: Self.callPriya)
        store.save()
        server.heldTaps[0].resume()
        await store.finishSaving()
        #expect(server.taps.map(\.answer) == [.yes])
        #expect(store.shownAnswer(Self.callPriya) == .yes && !store.isSaving)
    }

    // "Tapping the saved answer again takes the pick back." Break: going back to it leaving something to save, or
    // losing the day picked under a saved No.
    @Test func backToTheSavedAnswerLeavesNothingToSave() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        store.pick(then: .pickNewDay("2026-12-17"), for: Self.callPriya)
        await store.saveNow()
        store.pick(.yes, for: Self.callPriya)
        #expect(store.canSave)
        store.pick(.no, for: Self.callPriya)
        #expect(!store.canSave && store.picks.isEmpty)
        #expect(store.shownThen(Self.callPriya) == .pickNewDay("2026-12-17"))
    }

    // The stars chip moves on Save (Tim, 2026-12-20, "as drawn (45 → 125)"). Break: Today's chip waiting for the sheet
    // to close.
    @Test func theStarsChipMovesOnSave() async {
        let today = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: "{}"),
                accessToken: { realToken }))
        let store = await store(Server([Self.monday]))
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        #expect(today.starTotal == 125)
    }

    // Main spec F4 and the board's `Sheet/check-in · after a No`: a No asks "Still want to…?" with Skip lit (the
    // plain No); a pick that needs a day can't be saved until it has one; Yes closes the question. Break: a day-less
    // pick sent, or the question left after a Yes.
    @Test func aNoAsksWithSkipLitAndAPickWaitsForItsDay() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        #expect(store.shownThen(Self.callPriya) == .skip && store.canSave)
        store.pick(then: .pickNewDay(nil), for: Self.callPriya)
        #expect(store.shownThen(Self.callPriya) == .pickNewDay(nil))
        #expect(!store.canSave)
        store.pick(.yes, for: Self.run)
        await store.saveNow()
        #expect(server.taps.map(\.row.id) == [Self.run.id])
        #expect(store.shownThen(Self.callPriya) == .pickNewDay(nil))
        store.pick(then: .pickNewDay("2026-12-17"), for: Self.callPriya)
        await store.saveNow()
        #expect(server.taps.last?.then == .pickNewDay("2026-12-17"))
        #expect(store.shownThen(Self.callPriya) == .pickNewDay("2026-12-17"))
        // Skip goes back to the plain No.
        store.pick(then: .skip, for: Self.callPriya)
        await store.saveNow()
        #expect(server.taps.last?.answer == .no && server.taps.last?.then == nil)
        store.pick(.yes, for: Self.callPriya)
        #expect(store.shownThen(Self.callPriya) == nil)
    }

    // Break: one rhythm nudge waiting on two days answered as one row (from /code-review).
    @Test func theSameBubbleOnTwoDaysIsTwoRows() async {
        let tuesday = CheckInRow(
            day: "2026-12-15", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
            answers: [.yes, .moveToToday], needsAnswer: true)
        let store = await store(
            Server([Self.monday, CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [tuesday])]))
        store.pick(.yes, for: Self.textNoah)
        await store.saveNow()
        #expect(store.given[tuesday.id] == nil)
        #expect(store.left == 3)
    }

    // "A row that can't save keeps its pick … Couldn't save · Try again"; "the same answer sent twice counts once".
    // Break: a failed pick lost or shown as saved, the rows after it left without a word, or Try again sending a new
    // answer that could count twice.
    @Test func aSaveThatFailsKeepsThePicksAndTryAgainSendsThemAgain() async {
        let server = Server([Self.monday])
        server.tapsCome = .failed
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.run)
        await store.saveNow()
        #expect(server.taps.count == 1)
        #expect(store.couldntSave == [Self.callPriya.id, Self.run.id])
        #expect(store.shownAnswer(Self.callPriya) == .yes && store.given.isEmpty && !store.isSaving)
        server.tapsCome = nil
        await store.saveNow()
        #expect(server.taps.count == 3 && server.taps[0].actionId == server.taps[1].actionId)
        #expect(store.couldntSave.isEmpty && store.left == 1)
    }

    // Each row says how its own save went. Break: one row's failure marking the ones already saved, or the header.
    @Test func whatSavedBeforeAFailureStaysSaved() async {
        let server = Server([Self.monday])
        server.tapsCome = .failed
        server.onlyFor = [Self.run.id]
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.run)
        await store.saveNow()
        #expect(store.given[Self.callPriya.id]?.answer == .yes)
        #expect(store.couldntSave == [Self.run.id])
    }

    // "Nudges are sent before promises": a kept promise renews Noah's rhythm, which would take his nudge away before
    // its own answer got there. Break: the rows sent in the sheet's order.
    @Test func nudgesAreSentBeforePromises() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        for row in Self.monday.rows { store.pick(.yes, for: row) }
        await store.saveNow()
        #expect(server.taps.map(\.row.id) == [Self.textNoah.id, Self.callPriya.id, Self.run.id])
        #expect(store.notNeeded.isEmpty && store.allAnswered)
    }

    // "Rhythm nudges are sent first": Lunch with Noah covers his rhythm nudge. Break: nudges sent in the sheet's order,
    // so his picked Yes is thrown away unsent (/code-review).
    @Test func aRhythmNudgeIsSentBeforeAnotherNudgeForTheSameFriend() async {
        let lunch = Self.nudge("b0", "Lunch with Noah", .justInTime)
        let server = Server([Self.day([lunch, Self.textNoah])])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        for row in [lunch, Self.textNoah] { store.pick(.yes, for: row) }
        await store.saveNow()
        #expect(store.given[Self.textNoah.id]?.answer == .yes && store.given[lunch.id]?.answer == .yes)
    }

    // "Move to today is sent last": a kept promise covers the nudge. Break: the row saying "On today's board" when it
    // isn't there, or, when a row in between fails, "Couldn't save" on one that needs no answer (/code-review).
    @Test func aNudgeMovedToTodayGivesWayToAKeptPromise() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        server.tapsCome = .failed
        server.onlyFor = [Self.run.id]
        let store = await store(server)
        store.pick(.moveToToday, for: Self.textNoah)
        for row in [Self.callPriya, Self.run] { store.pick(.yes, for: row) }
        await store.saveNow()
        #expect(store.given[Self.textNoah.id] == nil)
        #expect(store.notNeeded == [Self.textNoah.id: "Covered by your other answer"])
        #expect(store.couldntSave == [Self.run.id])
    }

    // A pick the server refuses while its row still waits (a new day that has passed since) can never save. Break: Try
    // again sending it forever, or the row looking untapped with nothing said (/code-review).
    @Test func aPickTheServerRefusesAsksForAnother() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.tapsCome = .notWaiting
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        #expect(store.shownAnswer(Self.callPriya) == nil && !store.canSave)
        #expect(store.couldntSave == [Self.callPriya.id])
        store.pick(.no, for: Self.callPriya)
        #expect(store.couldntSave.isEmpty && store.canSave)
    }

    // Saved, but the reply was lost. Break: the row still saying "Couldn't save" once a read shows its answer
    // (/code-review).
    @Test func anAnswerThatDidSaveStopsSayingItDidnt() async {
        let server = Server([Self.monday])
        server.tapsCome = .failed
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        var kept = Self.callPriya
        kept.given = CheckInGiven(answer: .yes, then: nil, stars: 80)
        server.days = [Self.day([kept, Self.textNoah, Self.run])]
        await store.read()
        #expect(store.couldntSave.isEmpty && store.picks.isEmpty && store.allPicksSaved)
    }

    // Monday settles while a nudge you can leave still waits on it. Break: the saved rows losing their answer on the
    // open sheet and saying "No answer needed now" (/code-review).
    @Test func aSavedAnswerStaysWhenItsDaySettlesWithARowLeft() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        server.days = [Self.day([Self.run])]
        await store.read()
        #expect(store.given[Self.callPriya.id] == CheckInGiven(answer: .yes, then: nil, stars: 80))
        #expect(store.isQuiet(Self.callPriya) && !store.isQuiet(Self.run))
    }

    // The sheet left open overnight: Monday is finished and Tuesday waits. Break: "Welcome back … away since Mon" to
    // someone who wasn't away (/code-review).
    @Test func aFinishedDayGoesOnceAnotherDayWaits() async {
        let server = Server([Self.monday])
        let store = await store(server)
        for row in Self.monday.rows { store.pick(.yes, for: row) }
        await store.saveNow()
        let tuesday = CheckInRow(
            day: "2026-12-15", bubbleId: "b4", friendId: "leo", title: "Call Leo", kind: .promise,
            answers: [.yes, .no], needsAnswer: true)
        server.days = [CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [tuesday])]
        await store.read()
        #expect(store.rows.map(\.id) == [tuesday.id])
        #expect(store.eyebrow(today: "2026-12-16") == "Tuesday · 1 left")
    }

    // "Close without saving": closing settles a day all answered with its saved answers. Break: Finish later promising
    // to keep a change it loses, or the warning shown while the day still waits (/code-review).
    @Test func aChangeThatClosingWouldLoseSaysSo() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        store.pick(.no, for: Self.callPriya)
        #expect(!store.closingLosesAChange)
        store.pick(.yes, for: Self.textNoah)
        await store.saveNow()
        store.pick(.yes, for: Self.callPriya)
        #expect(store.closingLosesAChange)
        await store.saveNow()
        #expect(!store.closingLosesAChange)
    }

    // A changed answer brings Noah's nudge back, but the network drops before the read that shows it. Break: Try again
    // never reading, so the sheet says all answered while the nudge waits (/code-review).
    @Test func tryAgainStillReadsWhatAChangeBroughtBack() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        server.closes = []
        server.days = nil
        server.tapsCome = .failed
        server.onlyFor = [Self.run.id]
        store.pick(.no, for: Self.callPriya)
        store.pick(.yes, for: Self.run)
        await store.saveNow()
        server.days = [Self.monday]
        server.tapsCome = nil
        await store.saveNow()
        #expect(store.notNeeded.isEmpty && store.left == 1 && !store.done)
    }

    // Board `Sheet/check-in · can't count`: a day that closed meanwhile goes quiet, and the footer is Back to Today.
    // Break: its rows still tappable, or the sheet stuck on Finish later.
    @Test func aDayThatClosedMeanwhileGoesQuiet() async {
        let server = Server([Self.monday])
        server.tapsCome = .notWaiting
        let store = await store(server)
        server.days = []
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        #expect(store.closedDays == ["2026-12-14"])
        #expect(store.rows.count == 3)
        // Back to Today, but not "All answered": its rows settled unanswered (/code-review).
        #expect(store.done && !store.allAnswered)
        #expect(store.closedUnanswered.map(\.day) == ["2026-12-14"])
        #expect(store.pillWords(now: Self.closes.addingTimeInterval(-7200)) == nil)
        store.pick(.yes, for: Self.textNoah)
        await store.saveNow()
        #expect(server.taps.count == 1)
    }

    // The app coming back to the front reads again, and a day all answered has settled by then. Break: the sheet
    // closing by itself under your finger, or its rows gone (Tim, 2026-12-24: "it just disappears").
    @Test func aDayThatSettledStaysOnTheOpenSheet() async {
        let server = Server([Self.monday])
        let store = await store(server)
        for row in Self.monday.rows { store.pick(.yes, for: row) }
        await store.saveNow()
        server.days = []
        await store.read()
        #expect(store.shown && store.rows.count == 3)
        #expect(store.done && store.allAnswered && store.closedUnanswered.isEmpty)
        store.shown = false
        await store.read()
        #expect(store.days.isEmpty)
    }

    // Main spec F4: tapping the lit No again changes nothing. Break: it going back to the plain No, which deletes the
    // make-up promise picked under it (/code-review).
    @Test func tappingTheLitNoAgainKeepsWhatsPickedUnderIt() async {
        let server = Server([Self.monday])
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        store.pick(then: .pickNewDay("2026-12-17"), for: Self.callPriya)
        store.pick(.no, for: Self.callPriya)
        await store.saveNow()
        #expect(server.taps.count == 1)
        #expect(store.shownThen(Self.callPriya) == .pickNewDay("2026-12-17"))
    }

    // A row answered elsewhere (another phone) stops waiting; saving it here gets "not waiting". Break: the row still
    // tappable, so every save of it fails (/code-review), or gone from the open sheet.
    @Test func aRowAnsweredElsewhereSaysNoAnswerNeeded() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.days = [CheckInDay(day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.run])]
        server.tapsCome = .notWaiting
        store.pick(.yes, for: Self.textNoah)
        await store.saveNow()
        #expect(store.rows.map(\.id) == Self.monday.rows.map(\.id))
        #expect(store.notNeeded == [Self.textNoah.id: "No answer needed now"])
        #expect(store.picks.isEmpty && store.couldntSave.isEmpty && store.closedDays.isEmpty)
        #expect(store.left == 2)
    }

    // "Not waiting" and then the read fails too (the network dropped): the row says Couldn't save · Try again. Break:
    // the row left looking untapped with nothing said (Claude's review on #645).
    @Test func aRefusedTapWhoseReadFailsOffersTryAgain() async {
        let server = Server([Self.monday])
        let store = await store(server)
        server.tapsCome = .notWaiting
        server.days = nil
        store.pick(.yes, for: Self.textNoah)
        await store.saveNow()
        #expect(store.couldntSave == [Self.textNoah.id])
    }

    // A Yes on Basketball with Sam takes his rhythm nudge away; changing it to No brings it back. Break: the nudge
    // staying gone, so the sheet says all answered while it waits (/code-review).
    @Test func changingAnAnswerBringsBackARowItTookAway() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        server.days = [CheckInDay(day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.run])]
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        #expect(store.left == 1)
        server.closes = []
        server.days = [Self.monday]
        store.pick(.no, for: Self.callPriya)
        await store.saveNow()
        #expect(store.notNeeded.isEmpty && store.left == 2)
        #expect(store.given[Self.callPriya.id]?.answer == .no)
        #expect(!store.done)
    }

    // A day all answered stays listed until it settles. Break: coming back to the app popping open a check-in with
    // nothing left to answer (/code-review).
    @Test func aDayAllAnsweredDoesntOpenTheSheetByItself() async {
        let server = Server([Self.monday])
        let store = await store(server)
        for row in Self.monday.rows { store.pick(.yes, for: row) }
        await store.saveNow()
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

    // A kept promise renews Sam's rhythm, so his rhythm nudge on the same day stops waiting. Break: the row vanishing
    // from the open sheet (Tim, 2026-12-24: "it just disappears"), still tappable, or still there when it opens again.
    @Test func aRowAnotherAnswerCoveredStaysAndSaysSo() async {
        let server = Server([Self.monday])
        server.closes = [Self.textNoah.id]
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        #expect(store.rows.map(\.id) == Self.monday.rows.map(\.id))
        #expect(store.notNeeded == [Self.textNoah.id: "Covered by your other answer"])
        store.pick(.yes, for: Self.textNoah)
        #expect(store.picks.isEmpty && store.left == 1)
        store.shown = false
        server.days = [CheckInDay(day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.run])]
        await store.read()
        #expect(store.rows.map(\.id) == [Self.callPriya.id, Self.run.id])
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
        await store.saveNow()
        server.held[0].resume()
        await older.value
        #expect(store.days.count == 2)
        #expect(store.given[callLeo.id]?.answer == .yes)
    }
}

extension CheckInStore {
    /// Taps Save, and waits for it.
    func saveNow() async {
        save()
        await finishSaving()
    }
}
