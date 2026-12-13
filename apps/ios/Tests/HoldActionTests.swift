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
        // A commitment is magenta too, as in the motion prototype.
        #expect(HoldAction.promise.letGoStyle == .maroon)
        for action in [HoldAction.skip, .notToday, .callOff] { #expect(action.letGoStyle == .ink) }
    }

    /// Breaks if the hold stage goes off centre again (Tim, 2026-12-13: the top line and pills sat left of the middle
    /// whenever the board was scaled to the height): on a wide and a narrow phone the top line is across the middle,
    /// Did it and Promise end 16 pt in from the right edge, and setting aside starts at the left edge.
    @Test func theStageIsCentredOnTheScreen() {
        for stage in [CGSize(width: 402, height: 640), CGSize(width: 375, height: 560)] {
            #expect(HoldLayout.banner(in: stage).x == stage.width / 2)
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
    /// across the middle, and the stage spans the whole width, so its top line is in the middle of the screen.
    @Test func onAShortPhoneTheBoardAndStageAreCentred() {
        let board = CGSize(width: 402, height: 478)
        let area = CGSize(width: 375, height: 400)
        let scale = min(area.width / board.width, area.height / board.height)
        let inset = HoldLayout.boardInset(area: area, board: board, scale: scale)
        #expect(abs(inset * 2 + board.width * scale - area.width) < 0.001)
        #expect(inset > 10)
        let stage = HoldLayout.stage(area: area, below: 120)
        #expect(stage.width == area.width)
        #expect(HoldLayout.banner(in: stage).x == area.width / 2)
    }

    /// Breaks if the friend's name runs into their photo (in the motion prototype a long name was cut off at the left
    /// edge): the name starts at the page margin and ends before the photo.
    @Test func theNameEndsBeforeThePhoto() {
        let stage = CGSize(width: 375, height: 560)
        let photo = HoldLayout.friend(in: stage)
        let name = HoldLayout.name(in: stage)
        #expect(name.leading > 0)
        #expect(name.leading + name.width < photo.centre.x - photo.size / 2)
        #expect(name.width > 100)
    }
}
