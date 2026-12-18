import Foundation
import Testing

@testable import Nudge

/// "Latest ⌄" (spec 010, "Back to the newest"; Tim, 2026-12-17).
struct LatestRuleTests {
    /// Scrolled up more than a screen it shows; in between it stays as it was; near the bottom it hides. Break: the
    /// pill showing a little way up (it would flicker over the chips), or never hiding at the bottom.
    @Test func showsPastAScreenAndHidesNearTheBottom() {
        var rule = LatestRule()
        rule.scrolled(fromBottom: 500, screen: 600)
        #expect(!rule.shown)
        rule.scrolled(fromBottom: 700, screen: 600)
        #expect(rule.shown)
        rule.scrolled(fromBottom: 300, screen: 600)
        #expect(rule.shown)
        rule.scrolled(fromBottom: 20, screen: 600)
        #expect(!rule.shown)
    }

    /// Nudge's lines that come while it shows are counted ("2 new"), and the count starts again at the bottom. Break:
    /// counting lines that came while you were at the bottom, or "2 new" staying after you went down.
    @Test func countsNewLinesWhileUpThere() {
        var rule = LatestRule()
        rule.arrived(1)
        rule.scrolled(fromBottom: 900, screen: 600)
        rule.arrived(1)
        rule.arrived(1)
        #expect(rule.newCount == 2)
        rule.scrolled(fromBottom: 0, screen: 600)
        #expect(rule.newCount == 0)
    }
}
