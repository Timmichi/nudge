import CoreGraphics
import Testing

@testable import Nudge

/// Five or more bubbles on Today scroll sideways (spec F3): four in view and the next peeking in half off the right
/// edge, free scrolling with momentum and soft ends, landing on a bubble.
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

    /// Breaks if a flick's speed isn't capped: a hard flick on ten bubbles would glide all the way to the end. It goes a
    /// few bubbles at most, and lands on one.
    @Test func aHardFlickGoesAFewBubblesAtMost() {
        var s = strip((0..<10).map { "b\($0)" })
        s.dragBegan()
        _ = s.dragChanged(0.2)
        s.dragEnded(velocity: 100)
        run(&s, seconds: 4)
        #expect(s.scroll <= 5)
        #expect(s.scroll < s.maxScroll)
        #expect(s.scroll == s.scroll.rounded())
    }

    /// Breaks if the back-to-the-start button's rule changes: it shows only at the end, where the line is full.
    @Test func theEndIsWhereBackToTheStartShows() {
        var s = strip(["a", "b", "c", "d", "e", "f"])
        #expect(!s.atEnd)
        s.dragBegan()
        _ = s.dragChanged(2)
        s.dragEnded(velocity: 0)
        run(&s, seconds: 2)
        #expect(s.scroll == s.maxScroll)
        #expect(s.atEnd)
        #expect(s.progress == 1)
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
}
