import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge
@testable import NudgeUI

/// The streak and the stars at the top of Today, in one glass pill (Tim, 2026-12-23; `specs/008-stars-streak`, item 7).
@MainActor struct StreakPillTests {
    private func width(_ view: some View) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 1000, height: 1000)).width
    }

    // Break: a "0" beside a faded flame with no streak, or the 14 pt between the two left behind.
    @Test func withNoStreakThePillHoldsOnlyTheStars() {
        let number = { (text: String) in width(Text(text).font(NudgeFont.chip)) }
        let stars = width(GlowingStar()) + NudgeCount.chipGap + number("45") + 2 * NudgeCount.chipSide
        let flame = width(StreakFlame(days: 41)) + NudgeCount.chipGap + number("41") + NudgeCount.pillGap
        #expect(abs(width(StreakPill(streak: 0, stars: 45)) - stars) < 0.5)
        #expect(abs(width(StreakPill(streak: 41, stars: 45)) - stars - flame) < 0.5)
    }

    // Break: the pill taller or shorter than the menu button on the same row.
    @Test func thePillIsAsTallAsTheMenuButton() {
        let height = { (view: AnyView) in
            UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 1000, height: 1000)).height
        }
        #expect(
            height(AnyView(StreakPill(streak: 41, stars: 45)))
                == height(AnyView(MenuButton(onSoftPage: false, action: {}))))
    }
}
