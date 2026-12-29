import CoreGraphics
import Testing

@testable import Nudge

/// Five or more bubbles on Today scroll sideways (spec F3): four in view and the next peeking in half off the right
/// edge, free scrolling under the finger with soft ends, stopping on a bubble.
struct BubbleStripTests {
    private let zone = CGSize(width: 402, height: 430)

    private func strip(_ ids: [String]) -> BubbleStrip {
        var strip = BubbleStrip(zone: zone)
        strip.set(BubbleStrip.firstOrder(ids), glideToStart: false)
        return strip
    }

    private func run(_ strip: inout BubbleStrip, seconds: Double) {
        for _ in 0..<Int(seconds * 120) { strip.step(1.0 / 120) }
    }

    /// Breaks if the strip keeps the server's order as it is: the most important bubble would sit on the left edge
    /// instead of at the front (second from the left, the biggest), with the 4th to its left and the 5th peeking in.
    @Test func theMostImportantIsAtTheFront() {
        #expect(BubbleStrip.firstOrder(["a", "b", "c", "d", "e", "f"]) == ["d", "a", "b", "c", "e", "f"])
        let start = strip(["a", "b", "c", "d", "e", "f"])
        let sizes = (0..<4).map { start.target($0).size }
        #expect(sizes.max() == start.target(1).size)
    }

    /// Breaks if the strip's spacing changes so that four aren't in view: the 5th must sit half off the right edge
    /// (its centre near the edge, so it's clear there's more), and the 6th wait out of sight.
    @Test func fourAreInViewAndTheFifthPeeksIn() {
        let start = strip(["a", "b", "c", "d", "e", "f"])
        for k in 0..<4 {
            let x = start.target(k).spot.x
            #expect(x > 0 && x < zone.width)
        }
        #expect(abs(start.target(4).spot.x - zone.width) < 20)
        #expect(start.target(5).fade == 0)
        #expect(start.teasing)
    }

    /// Breaks if the landing spring goes: a drag of 1.4 bubbles let go slowly would stop between two bubbles instead
    /// of landing on one. Scrolling once also ends the "N more" pill.
    @Test func aScrollLandsOnABubble() {
        var s = strip(["a", "b", "c", "d", "e", "f"])
        s.dragBegan()
        let bumped = s.dragChanged(1.4)
        #expect(!bumped)
        s.dragEnded(velocity: 0)
        run(&s, seconds: 2)
        #expect(s.scroll == 2)
        #expect(!s.teasing)
        #expect(!s.moving)
    }

    /// Breaks if the ends lose their softness: pushed 2 bubbles past the start, the strip gives only a little, bumps
    /// once, and eases back to the start when let go; it never wraps round to the end.
    @Test func theEndsAreSoft() {
        var s = strip(["a", "b", "c", "d", "e", "f"])
        s.dragBegan()
        let first = s.dragChanged(-1)
        let again = s.dragChanged(-2)
        #expect(first && !again)
        #expect(s.scroll > s.minScroll - 1)
        s.dragEnded(velocity: 0)
        run(&s, seconds: 2)
        #expect(s.scroll == s.minScroll)
    }

    /// Spec F3 (Tim, 2026-12-28: "it feels too easy to swipe"). Breaks if a flick, however hard, throws the row past more
    /// than one bubble.
    @Test func aFlickGoesOneBubble() {
        for speed in [5.0, 20, 100] {
            var s = strip((0..<10).map { "b\($0)" })
            s.dragBegan()
            _ = s.dragChanged(0.2)
            s.dragEnded(velocity: speed)
            run(&s, seconds: 4)
            #expect(s.scroll == 2)
        }
    }

    /// Breaks if a light touch moves the row on: let go barely moving, it settles back.
    @Test func aLightTouchSettlesBack() {
        var s = strip((0..<10).map { "b\($0)" })
        s.dragBegan()
        _ = s.dragChanged(0.2)
        s.dragEnded(velocity: 1)
        run(&s, seconds: 4)
        #expect(s.scroll == s.minScroll)
    }

    /// Breaks if the row runs ahead of the finger: 100 pt of finger moves every bubble 100 pt.
    @Test func theRowStaysUnderTheFinger() {
        var s = strip((0..<10).map { "b\($0)" })
        let before = (0..<10).map { s.spot($0, at: s.scroll).x }
        s.dragBegan()
        _ = s.dragChanged(100 / s.travelPerBubble)
        for k in 0..<10 { #expect(abs(s.spot(k, at: s.scroll).x - before[k] + 100) < 0.001) }
    }

    /// Breaks if the pill's rule changes (spec F3, Tim 2026-12-13): at the start it reads "N more"; scrolled on by one
    /// bubble it's "Back to start"; at the end too; and gliding back makes it "N more" again.
    @Test func onePillSaysMoreAtTheStartAndBackToStartOnceScrolled() {
        var s = strip(["a", "b", "c", "d", "e", "f"])
        #expect(s.atStart)
        #expect(!s.atEnd)
        s.dragBegan()
        _ = s.dragChanged(1)
        s.dragEnded(velocity: 0)
        run(&s, seconds: 2)
        #expect(!s.atStart)
        s.dragBegan()
        _ = s.dragChanged(2)
        s.dragEnded(velocity: 0)
        run(&s, seconds: 2)
        #expect(s.scroll == s.maxScroll)
        #expect(s.atEnd)
        #expect(!s.atStart)
        s.glide(to: s.minScroll)
        run(&s, seconds: 2)
        #expect(s.atStart)
    }

    /// Breaks if a bubble leaving lays the strip out from scratch: everyone would shuffle. Spec F3: when one leaves, the
    /// most important still goes to the front and each of the rest takes the nearest open spot. Here A (front) leaves:
    /// B moves to the front, D and C stay where they are, and E comes in from the edge to B's old place.
    @Test func whenOneLeavesTheRestMoveTheLeast() {
        let s = strip(["a", "b", "c", "d", "e", "f"])
        let places = Dictionary(uniqueKeysWithValues: s.order.enumerated().map { ($1, s.spot($0, at: s.minScroll)) })
        #expect(s.order == ["d", "a", "b", "c", "e", "f"])
        #expect(s.rearranged(["b", "c", "d", "e", "f"], at: { places[$0] }) == ["d", "b", "e", "c", "f"])
    }

    /// Breaks if a slow release between two bubbles lands on the wrong one at some frame rates (CodeRabbit on #275): the
    /// landing spring's own speed would restart the free glide. Let go at 2.4 with no speed, it lands on 2 at 30, 60
    /// and 120 frames a second, and says it's moving until it has.
    @Test func aSlowReleaseLandsOnTheNearestBubbleAtAnyFrameRate() {
        for rate in [30.0, 60, 120] {
            var s = strip(["a", "b", "c", "d", "e", "f"])
            run(&s, seconds: 1)
            s.dragBegan()
            _ = s.dragChanged(1.4)
            s.dragEnded(velocity: 0)
            #expect(s.moving)
            for _ in 0..<Int(rate * 2) { s.step(1 / rate) }
            #expect(s.scroll == 2, "at \(rate) a second")
            #expect(!s.moving)
        }
    }

    /// Breaks if a glide keeps aiming past the end after the strip gets shorter (CodeRabbit on #275): heading for 7 of
    /// ten, then down to six bubbles, it would still travel toward 7 before coming back to 3.
    @Test func aGlideStaysWithinAStripThatGotShorter() {
        var s = strip((0..<10).map { "b\($0)" })
        s.glide(to: 7)
        s.step(1.0 / 60)
        s.set(BubbleStrip.firstOrder((0..<6).map { "b\($0)" }), glideToStart: false)
        var farthest = s.scroll
        for _ in 0..<240 {
            s.step(1.0 / 60)
            farthest = max(farthest, s.scroll)
        }
        // The glide's spring overshoots its end by a hair (about 0.01), not by four bubbles.
        #expect(farthest <= s.maxScroll + 0.05)
        #expect(s.scroll == s.maxScroll)
    }

    /// Breaks if lifting a bubble after a flick leaves the strip running on (CodeRabbit on #276): the held bubble would
    /// slide toward an end and fade away under the finger. Stopped, it only settles onto the nearest bubble.
    @Test func liftingABubbleStopsAFlick() {
        var s = strip((0..<10).map { "b\($0)" })
        s.dragBegan()
        _ = s.dragChanged(0.2)
        s.dragEnded(velocity: 6)
        s.step(1.0 / 60)
        let stoppedAt = s.scroll
        s.stop()
        run(&s, seconds: 2)
        #expect(abs(s.scroll - stoppedAt) <= 0.5)
        #expect(!s.moving)
    }

    /// Breaks if the strip still glides, coasts or springs with Reduce Motion on (CodeRabbit on #276): going back to
    /// the start and letting go of a flick each finish in one frame.
    @Test func withReduceMotionTheStripMovesInOneFrame() {
        var s = strip((0..<10).map { "b\($0)" })
        s.still = true
        s.dragBegan()
        _ = s.dragChanged(3.3)
        s.dragEnded(velocity: 6)
        s.step(1.0 / 60)
        // At 4.3, flicked on: the next one.
        #expect(s.scroll == 5)
        #expect(!s.moving)
        s.glide(to: s.minScroll)
        s.step(1.0 / 60)
        #expect(s.scroll == s.minScroll)
        #expect(!s.moving)
    }

    /// Breaks if a swipe can go on to the next day while bubbles are still to see (CodeRabbit on #279): near the end,
    /// "Back to start" already shows, but only right at the end does a swipe change day.
    @Test func onlyRightAtTheEndDoesASwipeGoOn() {
        var s = strip(["a", "b", "c", "d", "e", "f"])
        s.dragBegan()
        _ = s.dragChanged(1.7)
        #expect(s.atEnd)
        #expect(!s.atLast)
        _ = s.dragChanged(2)
        #expect(s.atLast)
        #expect(s.atFirst == false)
    }

    /// Breaks if a swipe that went on to change day leaves the strip past its end (CodeRabbit on #279): turned back, the
    /// leftover overscroll would hand the swipe over to changing day again instead of scrolling the bubbles.
    @Test func handingOverSettlesTheStripAtItsEnd() {
        var s = strip(["a", "b", "c", "d", "e", "f"])
        s.dragBegan()
        _ = s.dragChanged(2.5)
        #expect(s.scroll > s.maxScroll)
        s.dragEnded(velocity: 0)
        s.clampToEnds()
        #expect(s.scroll == s.maxScroll)
        #expect(s.atLast)
        #expect(!s.moving)
    }
}
