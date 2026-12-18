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
        let atTheBottom = rule.arrived([Self.nudge])
        rule.scrolled(fromBottom: 900, screen: 600)
        let first = rule.arrived([Self.nudge])
        let second = rule.arrived([Self.nudge])
        #expect(atTheBottom && !first && !second)
        #expect(rule.newCount == 2)
        rule.scrolled(fromBottom: 0, screen: 600)
        #expect(rule.newCount == 0)
    }

    /// Your own message always takes the chat to the newest, even from far up. Break: sending while scrolled up and
    /// your message, "cooking" and the answer all landing out of sight (from /code-review).
    @Test func yourMessageTakesYouToTheNewest() {
        var rule = LatestRule()
        rule.scrolled(fromBottom: 900, screen: 600)
        let follows = rule.arrived([ChatItem(body: .you(text: "make it Sunday", answered: false, change: nil))])
        #expect(follows && !rule.shown)
    }

    private static let nudge = ChatItem(body: .nudge(line: "Done.", fromAI: false, turn: nil))
}
