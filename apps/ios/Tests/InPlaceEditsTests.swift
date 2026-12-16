import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Edit in place (specs/013-edit-in-place; Tim's design, 2026-12-16): a sheet's changes saved in the background, one
/// save at a time, the latest winning, never replacing what's on screen. The saves stand in for the server (each one
/// answers as the test says, or waits until it lets it go) and the clock is fake.
@MainActor struct InPlaceEditsTests {
    private let clock = ManualClock()

    /// Basketball with Sam, Tue Dec 8.
    private static let basketball = PromiseCalls.Fields(
        text: "Basketball", details: "", countsAs: .meetUp, day: "2026-12-08", time: nil, place: "", friendIds: ["sam"])

    /// The server, as the saves see it: what each save changed, answered in turn.
    @MainActor final class Server {
        var answers: [InPlaceEdits.Outcome]
        /// What each save changed, as the change call sends it.
        private(set) var changes: [[String: String]] = []
        private(set) var undone: [String] = []
        /// The next save waits until `release()`.
        var holdNext = false
        private var held: CheckedContinuation<Void, Never>?

        init(_ answers: [InPlaceEdits.Outcome]) { self.answers = answers }

        func save(_ from: PromiseCalls.Fields, _ to: PromiseCalls.Fields) async -> InPlaceEdits.Outcome {
            changes.append(Self.changed(from, to))
            if holdNext {
                holdNext = false
                await withCheckedContinuation { held = $0 }
            }
            return answers.isEmpty ? .failed : answers.removeFirst()
        }

        func undo(_ changeId: String) async -> InPlaceEdits.Outcome {
            undone.append(changeId)
            if holdNext {
                holdNext = false
                await withCheckedContinuation { held = $0 }
            }
            return answers.isEmpty ? .failed : answers.removeFirst()
        }

        var isHolding: Bool { held != nil }

        func release() {
            held?.resume()
            held = nil
        }

        private static func changed(_ from: PromiseCalls.Fields, _ to: PromiseCalls.Fields) -> [String: String] {
            var sent: [String: String] = [:]
            if from.text != to.text { sent["text"] = to.text }
            if from.details != to.details { sent["details"] = to.details }
            if from.countsAs != to.countsAs { sent["countsAs"] = to.countsAs.rawValue }
            if from.day != to.day { sent["day"] = to.day }
            if from.time != to.time { sent["time"] = to.time ?? "none" }
            return sent
        }
    }

    private func edits(_ server: Server) -> InPlaceEdits {
        InPlaceEdits(Self.basketball, clock: clock) { _, from, to in
            await server.save(from, to)
        } undoMove: { changeId in
            await server.undo(changeId)
        }
    }

    /// Half a second with nothing changed: what's waiting goes.
    private func quietHalfSecond() async {
        await clock.waitForSleepers()
        clock.advance(by: InPlaceEdits.quiet)
        await Task.yield()
    }

    /// Waits, in real time (up to 5 s), until `done` holds.
    private func until(_ done: () -> Bool) async {
        for _ in 0..<5000 where !done() { try? await Task.sleep(for: .milliseconds(1)) }
    }

    private func with(_ edits: InPlaceEdits, _ change: (inout PromiseCalls.Fields) -> Void) {
        var fields = edits.shown
        change(&fields)
        edits.change(fields)
    }

    // Tim's own test: edit Details, close the keyboard, open it again and type before the save answers. Break: the
    // answer putting the saved "Bring the ball" back over what's being typed, or the new typing never saved.
    @Test func anAnswerNeverReplacesWhatsBeingTyped() async throws {
        let server = Server([.saved(changeId: nil), .saved(changeId: nil)])
        let edits = edits(server)
        server.holdNext = true
        edits.typing = true
        with(edits) { $0.details = "Bring the ball" }
        edits.typing = false
        await quietHalfSecond()
        await until { server.isHolding }
        // Typing again while that save is out: nothing waits for it.
        edits.typing = true
        with(edits) { $0.details = "Bring the ball and the pump" }
        server.release()
        await until { edits.saved.details == "Bring the ball" }
        #expect(edits.shown.details == "Bring the ball and the pump")
        edits.typing = false
        await quietHalfSecond()
        await until { edits.line == .saved }
        #expect(server.changes == [["details": "Bring the ball"], ["details": "Bring the ball and the pump"]])
    }

    // Tim's design: "a quick series of picks goes as one save". Break: a save for every turn of the time wheel.
    @Test func twoQuickPicksAreOneSave() async throws {
        let server = Server([.saved(changeId: nil)])
        let edits = edits(server)
        with(edits) { $0.time = "18:00" }
        await clock.waitForSleepers()
        clock.advance(by: .milliseconds(200))
        with(edits) { $0.time = "18:30" }
        clock.advance(by: .milliseconds(300))
        await quietHalfSecond()
        await until { edits.line == .saved }
        #expect(server.changes == [["time": "18:30"]])
    }

    // Break: a second save sent while the first is out (so they can land out of order and the older one win), or the
    // changes made meanwhile lost or sent one by one.
    @Test func theLatestWinsAfterASaveThatsOut() async throws {
        let server = Server([.saved(changeId: nil), .saved(changeId: nil)])
        let edits = edits(server)
        server.holdNext = true
        with(edits) { $0.time = "18:00" }
        await quietHalfSecond()
        await until { server.isHolding }
        with(edits) { $0.time = "18:30" }
        with(edits) { $0.countsAs = .call }
        await quietHalfSecond()
        #expect(server.changes.count == 1, "Nothing more goes while a save is out")
        server.release()
        await quietHalfSecond()
        await until { edits.line == .saved }
        #expect(server.changes == [["time": "18:00"], ["time": "18:30", "countsAs": "call"]])
        #expect(edits.shown.time == "18:30" && edits.shown.countsAs == .call)
    }

    // Break: a save that can't get through dropping the change, blocking the sheet, or Try again sending something
    // else (or nothing).
    @Test func aFailedSaveKeepsTheChangeAndTryAgainSendsIt() async throws {
        let server = Server([.failed, .saved(changeId: nil)])
        let edits = edits(server)
        with(edits) { $0.details = "Bring the ball" }
        await quietHalfSecond()
        await until { edits.line == .failed }
        #expect(edits.shown.details == "Bring the ball")
        // Changing something else meanwhile goes with it.
        with(edits) { $0.time = "18:00" }
        edits.tryAgain()
        await until { edits.line == .saved }
        #expect(edits.shown.details == "Bring the ball" && edits.shown.time == "18:00")
        #expect(server.changes == [["details": "Bring the ball"], ["details": "Bring the ball", "time": "18:00"]])
    }

    // Code review, 2026-12-16: a change the server says no to goes back to what it has. Break: the refused day staying
    // on screen and going out again with every later change, so Details never saves either.
    @Test func aRefusedChangeGoesBackAndTheNextSavesWithoutIt() async throws {
        let server = Server([.refused("past_due_day"), .saved(changeId: nil)])
        let edits = edits(server)
        with(edits) { $0.day = "2026-12-20" }
        await quietHalfSecond()
        await until { edits.refusal != nil }
        #expect(edits.shown.day == "2026-12-08")
        with(edits) { $0.details = "Bring the ball" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        #expect(server.changes == [["day": "2026-12-20"], ["details": "Bring the ball"]])
    }

    // Break: Undo doing nothing, or offering Undo again for the Undo.
    @Test func undoPutsBackWhatYouHadBefore() async {
        let server = Server([.saved(changeId: nil), .saved(changeId: nil)])
        let edits = edits(server)
        with(edits) { $0.details = "Bring the ball" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        edits.undo()
        await until { edits.saved.details == "" }
        #expect(server.changes == [["details": "Bring the ball"], ["details": ""]])
        #expect(edits.shown.details == "" && edits.line == nil)
    }

    // 2026-12-16, option (a): a moved day undone by the server's own Undo, so the Kept your word bonus comes back;
    // changed back only once that's too late. Break: Undo sending the day back as a second move, which ends the bonus.
    @Test func undoingAMoveUsesTheServersUndo() async {
        let server = Server([.saved(changeId: "move-1"), .saved(changeId: nil)])
        let edits = edits(server)
        with(edits) { $0.day = "2026-12-10" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        edits.undo()
        await until { edits.shown.day == "2026-12-08" }
        #expect(server.undone == ["move-1"] && server.changes == [["day": "2026-12-10"]])

        // Too late for the server's Undo: the day is changed back instead.
        server.answers = [.saved(changeId: "move-2"), .refused("too_late"), .saved(changeId: "move-3")]
        with(edits) { $0.day = "2026-12-11" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        edits.undo()
        await until { server.changes.count == 3 }
        #expect(server.undone == ["move-1", "move-2"] && server.changes.last == ["day": "2026-12-08"])
    }

    // Code review, 2026-12-16: a change saved while the server's Undo of a move is out stays saved. Break: Undo's
    // answer putting the old Counts as back as saved, so the change goes again (here, as the sheet closes).
    @Test func aChangeSavedWhileUndoIsOutStaysSaved() async {
        let server = Server([.saved(changeId: "move-1"), .saved(changeId: nil), .saved(changeId: nil)])
        let edits = edits(server)
        with(edits) { $0.day = "2026-12-10" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        server.holdNext = true
        edits.undo()
        await until { server.isHolding }
        with(edits) { $0.countsAs = .call }
        await quietHalfSecond()
        await until { edits.saved.countsAs == .call }
        server.release()
        await until { edits.shown.day == "2026-12-08" }
        edits.close()
        await quietHalfSecond()
        #expect(server.changes == [["day": "2026-12-10"], ["countsAs": "call"]])
        #expect(edits.saved.countsAs == .call && edits.saved.day == "2026-12-08")
    }

    // The Day page (2026-12-16): a move saved here ends the bonus at once, even for a promise whose copy isn't read
    // again; only the server's Undo of it brings it back. Break: a second move warned about as if the bonus were still
    // on offer, or a move changed back by hand counted as bringing it back.
    @Test func movesCountUntilTheServersUndoTakesThemBack() async {
        let server = Server([
            .saved(changeId: "move-1"), .saved(changeId: nil), .saved(changeId: "move-2"), .saved(changeId: "move-3"),
        ])
        let edits = edits(server)
        with(edits) { $0.day = "2026-12-10" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        #expect(edits.moves == 1 && edits.undoesMoveTo == "2026-12-08")
        edits.undo()
        await until { edits.shown.day == "2026-12-08" && edits.moves == 0 }
        #expect(edits.moves == 0 && edits.undoesMoveTo == nil)

        // Moved, then moved back by hand: two moves, so the bonus stays gone.
        with(edits) { $0.day = "2026-12-10" }
        await quietHalfSecond()
        await until { edits.line == .saved }
        with(edits) { $0.day = "2026-12-08" }
        await quietHalfSecond()
        await until { edits.saved.day == "2026-12-08" && edits.line == .saved }
        #expect(edits.moves == 2 && server.changes.count == 3)
    }
}
