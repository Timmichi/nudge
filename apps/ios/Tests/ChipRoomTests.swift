import NudgeUI
import SwiftUI
import Testing
import UIKit

/// The header's streak and stars chips keep their room (Tim, 2026-12-13: "very squished"): a chip is as wide as its art,
/// the gap, its number and the padding on both sides, even where its row is short of space. Break: taking `.fixedSize()`
/// off `Chip` lets a tight row squeeze it (the header squeezed both to about 60 pt): `aTightRowDoesNotSqueezeAChip` fails.
@MainActor
struct ChipRoomTests {
    private func width(_ view: some View, in proposed: CGFloat = 1000) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: proposed, height: 1000)).width
    }

    private var streak: some View { Chip(text: "41", label: "41 day streak") { StreakFlame(days: 41) } }

    @Test func aChipHasItsPaddingAndGap() {
        let art = width(StreakFlame(days: 41))
        let number = width(Text("41").font(NudgeFont.chip))
        #expect(abs(width(streak) - (art + NudgeCount.chipGap + number + 2 * NudgeCount.chipSide)) < 0.5)
    }

    @Test func aTightRowDoesNotSqueezeAChip() {
        // Offered less room than it needs, as the header's row does, it still takes its own width.
        #expect(abs(width(streak, in: 40) - width(streak)) < 0.5)
    }
}
