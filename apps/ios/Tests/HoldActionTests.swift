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
        for action in [HoldAction.skip, .notToday, .callOff] { #expect(action.letGoStyle == .ink) }
    }

    /// Breaks if a drop on Show up now takes the bubble off Today: like Promise, it floats home and its sheet opens, and
    /// the bubble stays until that sheet finishes it (spec F6).
    @Test func showUpNowKeepsTheBubble() {
        #expect(!HoldAction.showUpNow.leavesTheBoard)
        #expect(HoldAction.showedUp.leavesTheBoard)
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

    /// Breaks if the word under a held friend's photo drifts from their pips (spec F7: 5 Close, 4 Warm, 3 Steady, 2
    /// Needs care, 1 Drifting; the motion prototype shows it under the name, which is gone, Tim 2026-12-13).
    @Test func theWordUnderThePhotoFollowsThePips() {
        #expect((1...5).map(Standing.word) == ["Drifting", "Needs care", "Steady", "Warm", "Close"])
    }
}
