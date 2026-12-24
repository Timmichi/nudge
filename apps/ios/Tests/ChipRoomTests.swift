import NudgeUI
import SwiftUI
import Testing
import UIKit

/// Chips, and the header's streak and stars, keep their room (Tim, 2026-12-13: "very squished"): a chip is as wide as
/// its art, the gap, its number and the padding on both sides, even where its row is short of space. Break: taking
/// `.fixedSize()` off `Chip` lets a tight row squeeze it (the header squeezed both to about 60 pt):
/// `aTightRowDoesNotSqueezeAChip` fails.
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

    // Break: today's date is written only on the strip's card, so a label without it means VoiceOver never reads it.
    @Test func voiceOverReadsTodaysDate() {
        let some = DayStrip.todayLabel(date: "Tue, Nov 24", done: 1, total: 7, friends: 5)
        #expect(some == "Today, 1 of 7 done, 5 friends, Tue, Nov 24")
        let none = DayStrip.todayLabel(date: "Tue, Nov 24", done: 0, total: 0, friends: 0)
        #expect(none == "Today, nothing today, Tue, Nov 24")
    }

    // Break: the pill never stopping its growth at the accessibility sizes, going off the right edge of an iPhone 13
    // mini (375 pt) with a long streak and many stars, or the week's stars near the limit, beside the menu and the
    // day's name.
    @Test(
        arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5], [nil, 770])
    func thePillStaysOnAMini(_ size: DynamicTypeSize, week: Int?) {
        let header = TodayHeader(
            title: "Sun, Nov 29", shortTitle: "Sun 29", streak: 365, stars: 12_400, week: week.map { ($0, 800) }
        ).environment(\.dynamicTypeSize, size)
        #expect(width(header, in: 375) <= 375.5)
    }

    // Break: counts that keep growing with the text size, so at the accessibility sizes "41" and "45" are cut to "4".
    // Everything beside the name at its full width, and the short name at the smallest it may shrink to, fit a 13 mini.
    @Test(
        arguments: [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility5], [nil, 770])
    func noCountIsCutOff(_ size: DynamicTypeSize, week: Int?) {
        func full(_ title: String) -> CGFloat {
            width(
                TodayHeader(title: title, streak: 365, stars: 12_400, week: week.map { ($0, 800) }).fixedSize()
                    .environment(\.dynamicTypeSize, size))
        }
        let besideName = full("")
        let name = full("Wed 25") - besideName
        #expect(besideName + name * 0.5 <= 375.5, "beside \(besideName), name \(name)")
    }
}
