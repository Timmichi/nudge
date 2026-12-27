import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// The top while a held bubble is over an action (spec F6, frames `UpNext/holding-over` and `UpNext/holding-call-off`).
struct HoldActionTests {
    /// Breaks if a done goes dark like setting aside (step 2 shipped every "Let go" dark), or setting aside turns magenta.
    @Test func doneIsMagentaSettingAsideIsDark() {
        #expect(HoldAction.didIt.letGoStyle == .maroon)
        #expect(HoldAction.showedUp.letGoStyle == .maroon)
        // A commitment is magenta too, as in the motion prototype; so is Show up now (CLAUDE.md, colour).
        #expect(HoldAction.promise.letGoStyle == .maroon)
        #expect(HoldAction.showUpNow.letGoStyle == .maroon)
        for action in [HoldAction.skip, .callOff] { #expect(action.letGoStyle == .ink) }
    }

    /// Breaks if a drop on Show up now takes the bubble off Today: like Promise, it floats home and its sheet opens, and
    /// the bubble stays until that sheet finishes it (spec F6).
    @Test func showUpNowKeepsTheBubble() {
        #expect(!HoldAction.showUpNow.leavesTheBoard(.promise))
        #expect(HoldAction.showedUp.leavesTheBoard(.promise))
    }

    /// Spec 008 "Bubbles": tapping "Catch up with Leo" offers what you did, so Did it can't guess: the bubble floats home
    /// and its sheet opens. Breaks if a drop there takes it off Today, or a plain nudge's Did it starts asking.
    @Test func didItOnADueFriendKeepsTheBubble() {
        #expect(!HoldAction.didIt.leavesTheBoard(.rhythm))
        #expect(HoldAction.didIt.leavesTheBoard(.justInTime))
        #expect(HoldAction.didIt.leavesTheBoard(.birthday))
    }

    /// Tim, 2026-12-15: on a later day a promise has only Did it and Call it off (Show up now is about
    /// today), and calling it off there is before its day, so the top doesn't say what it costs; a nudge there has
    /// nothing to drop on. Breaks if Show up now shows on a later day, a nudge lifts there, or the words go wrong.
    @Test func aLaterDayHasOnlyShowedUpAndCallItOff() {
        let promise = Bubble(
            id: "p", kind: .promise, eyebrow: "Promise · Wed", title: "Jersey", stars: 20, person: .init(name: "Sam"))
        let rhythm = Bubble(
            id: "r", kind: .rhythm, eyebrow: "", title: "Call Leo", stars: 40, person: .init(name: "Leo"))
        #expect(HoldAction.actions(for: promise, laterDay: true) == [.showedUp, .callOff])
        #expect(HoldAction.actions(for: promise) == [.showedUp, .showUpNow, .callOff])
        #expect(HoldAction.actions(for: rhythm, laterDay: true).isEmpty)
        #expect(HoldAction.callOff.letGo(laterDay: true) == "Let go: call it off")
        #expect(HoldAction.callOff.letGo(laterDay: true, flameAtStake: true) == "Let go: call it off")
        #expect(HoldAction.callOff.letGo(flameAtStake: true) == "Let go: call it off · puts out your flame")
        // No flame, or nobody on it to be late. Break: a flame that's already out said to go out.
        #expect(HoldAction.callOff.letGo() == "Let go: call it off · counts as a miss")
        #expect(HoldAction.skip.letGo() == "Let go: skip")
        // Tim, 2026-12-16: done early, the bonus ends, said while it's on offer; on its day it's earned. Break: the
        // words missing early, or showing on its day.
        #expect(
            HoldAction.showedUp.letGo(laterDay: true, endsBonus: true)
                == "Let go: did it · ends the Kept your word bonus")
        #expect(HoldAction.showedUp.letGo(laterDay: true) == "Let go: did it")
        #expect(HoldAction.showedUp.letGo(endsBonus: true) == "Let go: did it")
    }

    /// Breaks if Show up now stays open on what it can't show up for (from CodeRabbit): a nudge moved to tomorrow (Not
    /// today on another phone). A promise later in the week still opens it.
    @Test func showUpNowFindsOnlyWhatItCanShowUpFor() {
        let noah = [TodayBoard.Friend(id: "f", shortName: "Noah", contactId: nil)]
        func item(_ id: String, promise: Bool) -> TodayBoard.Item {
            let card = PromiseItem(
                id: id, text: "Call", details: "", countsAs: .call, day: "2026-12-16", time: nil, place: nil,
                keptYourWord: true, state: "open",
                friends: noah.map { .init(id: $0.id, shortName: $0.shortName, contactId: nil, state: "open") })
            return TodayBoard.Item(
                id: id, kind: promise ? .promise : .rhythm, label: "", title: "Call", line: nil, stars: 20,
                countsAs: .call, friends: noah, promise: promise ? card : nil)
        }
        func day(_ date: String, _ open: [TodayBoard.Item]) -> TodayBoard.Day {
            .init(date: date, name: "", open: open, faces: [], done: 0, total: open.count)
        }
        let board = TodayBoard(
            hasFriends: true,
            days: [
                day("2026-12-15", [item("today", promise: false)]),
                day(
                    "2026-12-16",
                    [
                        item("moved", promise: false), item("later", promise: true),
                    ]),
            ])
        #expect(board.showUp("today")?.answering.day == "2026-12-15")
        #expect(board.showUp("later") != nil)
        #expect(board.showUp("moved") == nil)
        #expect(board.showUp("gone") == nil)
    }

    /// Breaks if the hold stage goes off centre again (Tim, 2026-12-13: the top line and pills sat left of the middle
    /// whenever the board was scaled to the height): on a wide and a narrow phone Did it and Promise end 16 pt in from
    /// the right edge, and setting aside starts at the left edge.
    @Test func theStageIsCentredOnTheScreen() {
        for stage in [CGSize(width: 402, height: 640), CGSize(width: 375, height: 560)] {
            for action in [HoldAction.didIt, .promise] {
                let pill = HoldLayout.pill(action, in: stage)
                #expect(pill.centre.x + pill.width / 2 == stage.width - 16)
                #expect(pill.alignment == .trailing)
            }
            let aside = HoldLayout.pill(.skip, in: stage)
            #expect(aside.centre.x - aside.width / 2 == 0)
            #expect(aside.alignment == .leading)
        }
    }

    /// Breaks if the board or the stage is drawn from the left edge again (the root of the off-centre stage, Tim
    /// 2026-12-13): on a 13 mini the board is scaled to the height (0.84), so it's narrower than the screen. It sits
    /// across the middle, and the stage spans the whole width, so its pills sit from the screen's own edges.
    @Test func onAShortPhoneTheBoardAndStageAreCentred() {
        let board = CGSize(width: 402, height: 478)
        let area = CGSize(width: 375, height: 400)
        let scale = min(area.width / board.width, area.height / board.height)
        let inset = HoldLayout.boardInset(area: area, board: board, scale: scale)
        #expect(abs(inset * 2 + board.width * scale - area.width) < 0.001)
        #expect(inset > 10)
        let stage = HoldLayout.stage(area: area, below: 120)
        #expect(stage.width == area.width)
    }

    /// Breaks if a right-hand pill's words are squeezed at large text sizes (from /code-review: a 200 pt lane cut off
    /// "Already showed up"): its lane spans the stage but for the edge margins, so it only wraps when the screen is full.
    @Test func aRightPillHasTheWholeWidth() {
        let stage = CGSize(width: 375, height: 560)
        for action in [HoldAction.didIt, .promise, .showedUp] {
            #expect(HoldLayout.pill(action, in: stage).width == stage.width - 32)
        }
    }

    /// Breaks if the held friend's photo moves off the middle again (Tim, 2026-12-13: "Why is the contact photo not
    /// centered?"; it sat right of the middle to leave room for the name, which is gone): on a wide and a narrow phone
    /// its middle is the screen's.
    @Test func theFriendIsInTheMiddle() {
        for stage in [CGSize(width: 402, height: 640), CGSize(width: 375, height: 560)] {
            #expect(HoldLayout.friend(in: stage).centre.x == stage.width / 2)
        }
    }
}
