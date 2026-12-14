import CoreGraphics
import Testing

@testable import Nudge

/// The bottom of a list condenses and comes back by spec 009's rule: 30 pt past where the scroll last turned, and
/// always back within 24 pt of the top. Break: condensing on any downward scroll, or not coming back near the top,
/// fails these.
struct CondenseRuleTests {
    /// Scrolls through `offsets` in turn and returns whether the bottom was condensed after each.
    private func condensed(_ offsets: [CGFloat]) -> [Bool] {
        var rule = CondenseRule()
        return offsets.map { rule.scrolled(to: $0) }
    }

    @Test func condensesOnlyAfter30PointsDown() {
        #expect(condensed([25, 30, 61]) == [false, false, true])
    }

    @Test func comesBackAfter30PointsUpFromTheTurn() {
        #expect(condensed([100, 400, 380, 369]) == [true, true, true, false])
    }

    @Test func comesBackNearTheTop() {
        #expect(condensed([200, 23]) == [true, false])
    }

    @Test func staysOpenAfterTheCircleBringsTheTabsBack() {
        var rule = CondenseRule()
        _ = rule.scrolled(to: 100)
        rule.expanded(at: 100)
        let shown = [99, 120, 131].map { rule.scrolled(to: $0) }
        #expect(shown == [false, false, true])
    }
}
