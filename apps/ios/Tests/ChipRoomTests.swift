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
        // Only Nudge's optional bubble for Sam is on it. Break: "0 of 0 done".
        let optional = DayStrip.todayLabel(date: "Tue, Nov 24", done: 0, total: 0, friends: 1)
        #expect(optional == "Today, 1 friend, Tue, Nov 24")
    }

    // Break: the pill never stopping its growth at the accessibility sizes, going off the right edge of an iPhone 13
    // mini (375 pt) with a long streak and many stars, or the week's stars near the limit, beside the menu and the
    // day's name.
    @Test(
        arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5], [nil, 770])
    func thePillStaysOnAMini(_ size: DynamicTypeSize, week: Int?) {
        let header = TodayHeader(title: "May 30", streak: 365, stars: 12_400, week: week.map { ($0, 800) })
            .environment(\.dynamicTypeSize, size)
        #expect(width(header, in: 375) <= 375.5)
    }

    // Break: counts that keep growing with the text size, so at the accessibility sizes "41" and "45" are cut to "4".
    // Everything beside the name at its full width, and the widest date as small as it may get, fit a 13 mini.
    @Test(
        arguments: [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility5], [nil, 770])
    func noCountIsCutOff(_ size: DynamicTypeSize, week: Int?) {
        func full(_ title: String) -> CGFloat {
            width(
                TodayHeader(title: title, streak: 365, stars: 12_400, week: week.map { ($0, 800) }).fixedSize()
                    .environment(\.dynamicTypeSize, size))
        }
        let besideName = full("")
        let name = full("May 30") - besideName
        #expect(besideName + name * 0.5 <= 375.5, "beside \(besideName), name \(name)")
    }

    // Break: a pill as wide on a narrow screen (Display Zoom, 320 pt) as on a mini: "770 / 800", or large text, left
    // the day's name so little room that "Today" was cut to "To…". There the pill keeps the total at the usual size.
    @Test func theNameKeepsItsRoomOnANarrowScreen() async throws {
        let total = try await starSide(week: nil, .large, in: 320)
        #expect(try await abs(starSide(week: 770, .xxxLarge, in: 320) - total) < 0.5)
        #expect(try await starSide(week: 770, .large, in: 375) > total + 20)
        func full(_ title: String, _ size: DynamicTypeSize) -> CGFloat {
            width(
                TodayHeader(title: title, streak: 365, stars: 12_400).fixedSize().environment(\.dynamicTypeSize, size))
        }
        // The widest date at large text, as small as it may get.
        let name = full("May 30", .xxxLarge) - full("", .xxxLarge)
        #expect(full("", .large) + name * 0.35 <= 320.5, "beside \(full("", .large)), name \(name)")
    }

    /// From the pill's star to the right edge, with the header on a screen this wide.
    private func starSide(week: Int?, _ size: DynamicTypeSize, in screen: CGFloat) async throws -> CGFloat {
        var side: CGFloat?
        let header = TodayHeader(streak: 41, stars: 1234, week: week.map { ($0, 800) })
            .overlayPreferenceValue(StarAnchor.self) { star in
                GeometryReader { row in
                    Color.clear.onChange(of: star.map { row.size.width - row[$0].minX }, initial: true) { side = $1 }
                }
            }
            .environment(\.dynamicTypeSize, size)
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.frame = CGRect(x: 0, y: 0, width: screen, height: 200)
        window.rootViewController = UIHostingController(rootView: header)
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        return try #require(side)
    }
}
