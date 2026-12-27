import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The check-in's answers, picked with a tap and sent by Save (specs/008-stars-streak, "The check-in"), with the server
/// stood in for at `CheckInSource`.
@MainActor struct CheckInTests {
    /// Stands in for the server: what waits (nil: the read fails), and what each answer sent comes to.
    @MainActor final class Server: CheckInSource {
        var rows: [CheckInRow]?
        /// What the next answers come to: saved unless set.
        var answersCome: CheckInSent?
        /// The rows a saved answer takes away, by the row answered.
        var closes: [String: [String]] = [:]
        private(set) var sent: [CheckInSend] = []
        /// Holds the next answer until `held` is resumed, as a slow network would.
        var holdNext = false
        private(set) var held: CheckedContinuation<Void, Never>?
        /// Holds the next read the same way.
        var holdRead = false
        private(set) var heldRead: CheckedContinuation<Void, Never>?

        init(_ rows: [CheckInRow]) { self.rows = rows }

        func waiting() async -> [CheckInRow]? {
            let answer = rows
            if holdRead {
                holdRead = false
                await withCheckedContinuation { heldRead = $0 }
            }
            return answer
        }

        func answer(_ send: CheckInSend) async -> CheckInSent {
            sent.append(send)
            if holdNext {
                holdNext = false
                await withCheckedContinuation { held = $0 }
            }
            if let answersCome { return answersCome }
            if let i = rows?.firstIndex(where: { $0.id == send.row.id }) { rows?[i].given = send.given }
            let closed = closes[send.row.id] ?? []
            rows?.removeAll { closed.contains($0.id) }
            return .saved(stars: StarsNow(total: 400, week: 270), closed: closed)
        }
    }

    // Wed Dec 30's two questions, as board b3 draws them.
    static let mom = CheckInRow(
        day: "2026-12-30", bubbleId: "call", friendId: "mom", name: "Mom", kind: .promise, promised: .did("call Mom"))
    static let leo = CheckInRow(day: "2026-12-30", bubbleId: "due", friendId: "leo", name: "Leo", kind: .dueDay)

    private func opened(_ rows: [CheckInRow] = [mom, leo]) async -> (CheckInStore, Server) {
        let server = Server(rows)
        let store = CheckInStore(source: server)
        await store.read()
        return (store, server)
    }

    private func question(_ store: CheckInStore, _ row: CheckInRow) throws -> CheckInQuestion {
        try #require(store.questions.first { $0.rows.contains { $0.id == row.id } })
    }

    // Break: the sheet not opening by itself with something waiting, or opening again on every read.
    @Test func opensByItselfOnceAnOpen() async {
        let (store, _) = await opened()
        #expect(store.shown)
        #expect(store.left == 2)
        store.shown = false
        await store.read()
        #expect(!store.shown)
    }

    // What waits for the check-in (the flame's full screens) goes on when it can't be read; it still opens at the next
    // read. Break: a check-in that didn't load holding back Today's own screens all day.
    @Test func aFailedReadEndsItsTurn() async {
        let server = Server([Self.leo])
        let store = CheckInStore(source: server)
        #expect(store.mayOpen)
        server.rows = nil
        await store.read()
        #expect(!store.mayOpen && !store.shown)
        server.rows = [Self.leo]
        await store.read()
        #expect(store.shown && !store.mayOpen)
    }

    // Break: everything answered this morning popping the sheet open again each time you come back to the app.
    @Test func everythingAnsweredDoesntOpenIt() async {
        var answered = Self.mom
        answered.given = CheckInGiven(answer: .yes)
        let (store, _) = await opened([answered])
        #expect(!store.shown)
        #expect(store.left == 0)
    }

    // "A tap picks and Save sends: nothing leaves the sheet while it's open." Break: an answer sent on its tap, or the
    // question not picked staying unanswered being counted as done.
    @Test func aTapOnlyPicksAndSaveSendsWhatsPicked() async throws {
        let (store, server) = await opened()
        store.pick(.notYet, for: try question(store, Self.mom))
        #expect(server.sent.isEmpty)
        #expect(store.left == 2)
        store.save()
        await store.finishSaving()
        #expect(server.sent.map(\.given) == [CheckInGiven(answer: .notYet)])
        #expect(store.left == 1)
        #expect(!store.done)
    }

    // "'Did you catch up with Leo yesterday?' Yes (then what you did)." Break: Save sending a Yes with nothing said
    // about what you did, or the kind you tapped not going with it.
    @Test func aYesToADueDaySaysWhatYouDidBeforeItSaves() async throws {
        let (store, server) = await opened([Self.leo])
        store.pick(.yes, for: try question(store, Self.leo))
        #expect(!store.canSave)
        store.pick(CountsAs.call, for: try question(store, Self.leo))
        store.save()
        await store.finishSaving()
        #expect(server.sent.map(\.given) == [CheckInGiven(answer: .yes, countsAs: .call)])
        #expect(store.done)
    }

    // "Picks not saved are kept until the app is closed." Break: Finish later, or the read it makes, dropping them.
    @Test func finishLaterKeepsWhatsPicked() async throws {
        let (store, server) = await opened()
        store.pick(.letGo, for: try question(store, Self.mom))
        store.shown = false
        await store.read()
        #expect(store.shownPick(try question(store, Self.mom))?.answer == .letGo)
        #expect(server.sent.isEmpty)
    }

    // "Another pick on a saved row replaces it"; going back to the saved one leaves nothing to save. Break: a saved
    // question that can't be changed, or Save sending the answer it already has.
    @Test func anotherPickReplacesASavedAnswer() async throws {
        let (store, server) = await opened([Self.mom])
        store.pick(.notYet, for: try question(store, Self.mom))
        store.save()
        await store.finishSaving()
        store.pick(.yes, for: try question(store, Self.mom))
        #expect(!store.done)
        store.pick(.notYet, for: try question(store, Self.mom))
        #expect(!store.canSave)
        store.pick(.cancelled, for: try question(store, Self.mom))
        store.save()
        await store.finishSaving()
        #expect(server.sent.map(\.given.answer) == [.notYet, .cancelled])
    }

    // "Missed dates of one repeating promise share one question, and you tick the days you did." Break: one question a
    // date, Save with no date ticked, or an unticked date sent as a Yes.
    @Test func missedDatesShareAQuestionAndYouTickTheDays() async throws {
        let dates = ["2026-12-28", "2026-12-29", "2026-12-30"].map { day in
            CheckInRow(
                day: day, bubbleId: "call-\(day)", friendId: "mom", name: "Mom", kind: .promise,
                promised: .did("call Mom"), regularId: "daily")
        }
        let (store, server) = await opened(dates)
        #expect(store.left == 1)
        let question = try #require(store.questions.first)
        store.pick(.yes, for: question)
        #expect(!store.canSave)
        store.tick("2026-12-28", for: question)
        store.tick("2026-12-30", for: question)
        store.save()
        await store.finishSaving()
        #expect(
            server.sent.map { [$0.row.day, $0.given.answer.rawValue] } == [
                ["2026-12-28", "yes"], ["2026-12-29", "not_yet"], ["2026-12-30", "yes"],
            ])
        #expect(store.shownPick(try #require(store.questions.first))?.dates == ["2026-12-28", "2026-12-30"])
    }

    // "A row that can't save says 'Couldn't save · Try again'", and the same answer sent twice counts once. Break: the
    // pick lost, the question after it left without a word, or Try again making a new answer that could count twice.
    @Test func tryAgainSendsTheSameAnswers() async throws {
        let (store, server) = await opened()
        store.pick(.yes, for: try question(store, Self.mom))
        store.pick(.notYet, for: try question(store, Self.leo))
        server.answersCome = .failed
        store.save()
        await store.finishSaving()
        #expect(store.couldntSave == ["call", "due"])
        #expect(store.left == 2)
        server.answersCome = nil
        store.save()
        await store.finishSaving()
        #expect(store.couldntSave.isEmpty)
        #expect(store.done)
        #expect(server.sent.map(\.row.bubbleId) == ["due", "due", "call"])
        #expect(server.sent[0].actionId == server.sent[1].actionId)
    }

    // The answer was refused while the question still waits. Break: Try again sending it forever, or the card looking
    // untapped with nothing said.
    @Test func anAnswerTheServerRefusesAsksForAnother() async throws {
        let (store, server) = await opened([Self.mom])
        store.pick(.yes, for: try question(store, Self.mom))
        server.answersCome = .notWaiting
        store.save()
        await store.finishSaving()
        #expect(store.pickAgain == ["call"])
        #expect(store.shownPick(try question(store, Self.mom)) == nil)
        #expect(!store.canSave)
    }

    // Answered on another phone, or past its 6 days, while the sheet is open. Break: the card vanishing under your
    // finger (Tim, 2026-12-24), or still taking picks that can never save.
    @Test func aQuestionThatStoppedWaitingStaysAndGoesQuiet() async throws {
        let (store, server) = await opened()
        server.rows = [Self.leo]
        await store.read()
        let question = try question(store, Self.mom)
        #expect(store.quiet(question) == "No answer needed now.")
        store.pick(.yes, for: question)
        #expect(store.shownPick(question) == nil)
        #expect(store.left == 1)
    }

    // Leo's due day and a promise to him wait together: his due day's answer goes first, since the kept promise would
    // take it away. Break: the Yes you picked for the due day thrown away unsent.
    @Test func dueDaysAreSentBeforePromises() async throws {
        let promise = CheckInRow(
            day: "2026-12-30", bubbleId: "game", friendId: "leo", name: "Leo", kind: .promise,
            promised: .did("play a game with Leo"))
        let (store, server) = await opened([promise, Self.leo])
        server.closes = [promise.id: [Self.leo.id]]
        store.pick(.yes, for: try question(store, promise))
        store.pick(CountsAs.text, for: try question(store, Self.leo))
        store.save()
        await store.finishSaving()
        #expect(server.sent.map(\.row.bubbleId) == ["due", "game"])
    }

    // Break: a tap while it saves changing the answer on screen but not the one sent, or a second Save sending twice.
    @Test func tapsDoNothingWhileItSaves() async throws {
        let (store, server) = await opened([Self.mom])
        store.pick(.yes, for: try question(store, Self.mom))
        server.holdNext = true
        store.save()
        #expect(await eventually { server.held != nil })
        store.pick(.letGo, for: try question(store, Self.mom))
        store.save()
        server.held?.resume()
        await store.finishSaving()
        #expect(server.sent.map(\.given.answer) == [.yes])
        #expect(store.shownPick(try question(store, Self.mom))?.answer == .yes)
    }

    // Break: a read that started before an answer saved coming back after it, and showing the question unanswered.
    @Test func anOlderReadDoesntUndoAnAnswer() async throws {
        let (store, server) = await opened([Self.mom])
        server.holdRead = true
        let reading = Task { await store.read() }
        #expect(await eventually { server.heldRead != nil })
        store.pick(.yes, for: try question(store, Self.mom))
        store.save()
        await store.finishSaving()
        server.heldRead?.resume()
        await reading.value
        #expect(store.left == 0)
        #expect(store.done)
    }

    // The chip on Today moves with each answer (specs/008-stars-streak, "Stars"). Break: it waiting for the sheet to
    // close.
    @Test func theStarsChipMovesOnSave() async throws {
        let (store, _) = await opened([Self.mom])
        store.pick(.yes, for: try question(store, Self.mom))
        await confirmation { moved in
            let listening = NotificationCenter.default.addObserver(
                forName: CheckInStore.starsMoved, object: nil, queue: nil
            ) { note in
                if note.object as? StarsNow == StarsNow(total: 400, week: 270) { moved() }
            }
            store.save()
            await store.finishSaving()
            NotificationCenter.default.removeObserver(listening)
        }
    }
}
