import CoreGraphics
import Testing

@testable import Nudge

/// Today's bubbles on the strip or in a cluster, as the board lays them out (spec F3).
@MainActor
struct BubbleMotionTests {
    private let zone = CGSize(width: 402, height: 400)

    /// Spec F3: the most important bubble takes the front (the strip's second place). Break: the strip keeping its old
    /// order when a refresh brings the same bubbles in a new order of importance, so the new top one stays off-screen.
    @Test func theSameBubblesInANewOrderPutTheMostImportantInFront() {
        let motion = BubbleMotion()
        motion.arrangeStrip(
            ["a", "b", "c", "d", "e", "f"], zone: zone, entry: .zero, floor: 400, fresh: true, teasing: false,
            inPlace: false)
        #expect(motion.strip?.order[1] == "a")
        // E became the most important (a promise moved to 6 PM today).
        motion.arrangeStrip(
            ["e", "a", "b", "c", "d", "f"], zone: zone, entry: .zero, floor: 400, fresh: false, teasing: false,
            inPlace: false)
        #expect(motion.strip?.order[1] == "e")
    }

    /// Break: a rescale (larger text, a new width) shuffling the strip: the very same list keeps its places.
    @Test func theVerySameListKeepsItsPlaces() {
        let motion = BubbleMotion()
        let ids = ["a", "b", "c", "d", "e", "f"]
        motion.arrangeStrip(ids, zone: zone, entry: .zero, floor: 400, fresh: true, teasing: false, inPlace: false)
        let before = motion.strip?.order
        motion.arrangeStrip(
            ids, zone: CGSize(width: 440, height: 380), entry: .zero, floor: 380, fresh: false, teasing: false,
            inPlace: false)
        #expect(motion.strip?.order == before)
    }

    // MARK: Four or fewer that don't fit

    /// Today's board on an iPhone 18 Pro, with no hint showing.
    private let room = BubbleMotion.Room(
        spots: TodayView.spots, entry: CGPoint(x: 482, y: 239), width: 402, floor: 464, fullFloor: 464, inset: 0,
        strip: CGSize(width: 402, height: 430))

    /// Laid out, then measured one by one, as the view does it.
    private func board(_ radii: [CGFloat], inPlace: Bool = false) -> BubbleMotion {
        let motion = BubbleMotion()
        let ids = Array(["a", "b", "c", "d", "e"].prefix(radii.count))
        motion.layOut(ids, in: room, fresh: true, teasing: false, inPlace: inPlace)
        for (id, radius) in zip(ids, radii) { motion.setRadius(radius, for: id) }
        return motion
    }

    private func scroll(_ strip: BubbleStrip, by units: Double) -> BubbleStrip {
        var strip = strip
        strip.dragBegan()
        _ = strip.dragChanged(units)
        strip.dragEnded(velocity: 0)
        for _ in 0..<240 { strip.step(1.0 / 120) }
        return strip
    }

    /// Breaks if the count alone still decides: three bubbles with long names and words were pressed into a cluster
    /// with their words over each other. The first two must be wholly in view, with the third peeking in.
    @Test func threeThatDontFitScrollSideways() throws {
        let radii: [CGFloat] = [123, 123, 128]
        let strip = try #require(board(radii).strip)
        for k in 0..<2 {
            let x = strip.target(k).spot.x
            #expect(x - radii[k] >= 0 && x + radii[k] <= 402)
        }
        let third = strip.target(2)
        #expect(third.spot.x - radii[2] < 402 - 40 && third.spot.x + radii[2] > 402 + 40)
        #expect(strip.more == 1)
        // None touches another more than the float lets it, and each is at its own size.
        for i in 0..<3 {
            for j in (i + 1)..<3 {
                let a = strip.target(i).spot
                let b = strip.target(j).spot
                #expect(hypot(a.x - b.x, a.y - b.y) >= (radii[i] + radii[j]) * 0.9)
            }
            #expect(strip.target(i).size == 1)
        }
    }

    /// Breaks if the strip stops on a bubble instead of at its end: the last one's words would stay cut off at the edge.
    @Test func theLastOneComesWhollyIntoView() throws {
        for radii: [CGFloat] in [[123, 123, 128], [103, 99, 95, 123]] {
            let end = scroll(try #require(board(radii).strip), by: 9)
            let last = end.target(radii.count - 1)
            #expect(last.spot.x - radii.last! >= 0 && last.spot.x + radii.last! <= 402)
            #expect(end.atLast && !end.moving)
            #expect(end.more == 1)
        }
    }

    /// Breaks if five long ones lose the pill that says how many more there are, or it counts one that is in view.
    @Test func onlyFiveOrMoreHaveThePill() throws {
        #expect(try #require(board([123, 123, 128]).strip).hasPill == false)
        let five = try #require(board([123, 123, 128, 123, 123]).strip)
        #expect(five.hasPill && five.wide)
        #expect(five.more == five.order.indices.count { five.target($0).spot.x + 123 > 402 })
    }

    /// Breaks if bubbles of a usual size are sent to the strip too: four or fewer that fit stay in their cluster.
    @Test(arguments: [[99, 103, 103], [89, 72, 99, 107], [123, 123], [103, 99, 123]] as [[CGFloat]])
    func theOnesThatFitStayInACluster(radii: [CGFloat]) {
        #expect(board(radii).strip == nil)
    }

    /// Breaks if another day's bubbles show in a cluster first and then glide out to the strip: they slide in already
    /// at rest where they belong.
    @Test func anotherDaysArriveOnTheStrip() throws {
        let motion = board([123, 123, 128], inPlace: true)
        let strip = try #require(motion.strip)
        for (k, id) in strip.order.enumerated() {
            let body = try #require(motion.physics.body(id))
            let spot = strip.target(k).spot
            #expect(hypot(body.position.x - spot.x, body.position.y - spot.y) < 12)
        }
    }

    /// Breaks if answering one leaves the last two scrolling with an empty right side: once they fit, they gather.
    @Test func onceTheyFitTheyGather() {
        let motion = board([123, 123, 128])
        motion.layOut(["a", "b"], in: room, fresh: false, teasing: false, inPlace: false)
        #expect(motion.strip == nil)
    }

    /// Breaks if a bubble arriving mid-swipe, too big for the others to stay as they were, makes the strip jump by all
    /// the finger has travelled so far.
    @Test func aNewStripMidSwipeStartsFromTheFinger() throws {
        let motion = board([72, 72, 72, 72, 72])
        #expect(try #require(motion.strip).wide == false)
        motion.scrollBegan()
        _ = motion.scroll(travel: -100)
        for (id, radius) in [("a", 123), ("b", 123), ("c", 128)] as [(String, CGFloat)] {
            motion.setRadius(radius, for: id)
        }
        let strip = try #require(motion.strip)
        #expect(strip.wide)
        _ = motion.scroll(travel: -100)
        #expect(motion.strip?.scroll == strip.scroll)
        _ = motion.scroll(travel: -130)
        #expect(try #require(motion.strip).scroll > strip.scroll)
    }

    /// Breaks if the hint, which takes some of the room, moves the bubbles onto the strip and back as it comes and goes,
    /// or pushes long ones on the strip over the screen's edge.
    @Test func theHintNeverMovesThem() throws {
        let motion = board([89, 72, 99, 107])
        let hinted = BubbleMotion.Room(
            spots: room.spots, entry: room.entry, width: 402, floor: 380, fullFloor: 464, inset: 0, strip: room.strip)
        motion.layOut(["a", "b", "c", "d"], in: hinted, fresh: false, teasing: false, inPlace: false)
        #expect(motion.strip == nil)

        let long = board([123, 123, 128])
        let before = try #require(long.strip).target(1).spot
        long.layOut(["a", "b", "c"], in: hinted, fresh: false, teasing: false, inPlace: false)
        #expect(try #require(long.strip).target(1).spot == before)
    }
}
