import CoreGraphics
import NudgeUI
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
        let ids = "abcdefghijkl".prefix(radii.count).map(String.init)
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
            let start = try #require(board(radii).strip)
            let end = scroll(start, by: 5)
            let last = end.target(radii.count - 1)
            #expect(last.spot.x - radii.last! >= 0 && last.spot.x + radii.last! <= 402)
            #expect(end.atLast && !end.moving)
            #expect(end.more == start.more)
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

    /// Five big bubbles as they stand on Today, at uneven distances, settled.
    private func bigOnes() -> BubbleMotion {
        let motion = board([108, 109, 116, 99, 100])
        for _ in 0..<240 { _ = motion.step(1.0 / 120) }
        return motion
    }

    /// Spec F3: big bubbles stay under the finger. Breaks if they spring after it, or go faster or slower as each one
    /// passes (Tim, 2026-12-28: "the bubbles move weirdly now").
    @Test func bigBubblesStayUnderTheFinger() throws {
        let motion = bigOnes()
        let before = motion.physics.bodies
        motion.scrollBegan()
        // A quick swipe: 300 pt to the left in a third of a second.
        for frame in 1...40 {
            let travel = CGFloat(frame) * -7.5
            _ = motion.scroll(travel: travel)
            _ = motion.step(1.0 / 120)
            for body in before {
                let now = try #require(motion.physics.body(body.id)).position.x
                // Only its own float, 4 pt either way.
                #expect(abs(now - body.position.x - travel) <= 9)
            }
        }
    }

    /// The same for usual bubbles in two rows, the row on most days. The room they give each other as the front one
    /// grows takes a bubble up to about 26 pt off its line. Left to spring after the finger, they were 140 to 226 pt off.
    @Test func usualBubblesStayUnderTheFinger() throws {
        // Enough of them that the swipe never reaches the end, where the row moves less than the finger.
        let motion = board([88, 84, 86, 88, 84, 86, 88, 84, 86, 88, 84, 86])
        #expect(try #require(motion.strip).wide == false)
        for _ in 0..<240 { _ = motion.step(1.0 / 120) }
        let before = motion.physics.bodies
        motion.scrollBegan()
        for frame in 1...40 {
            let travel = CGFloat(frame) * -7.5
            _ = motion.scroll(travel: travel)
            _ = motion.step(1.0 / 120)
            for body in before {
                let now = try #require(motion.physics.body(body.id)).position.x
                #expect(abs(now - body.position.x - travel) <= 30)
            }
        }
    }

    /// Breaks if a bubble fades out while it's still in view, or comes in see-through (Tim's recording, 2026-12-28).
    @Test func aBubbleInViewIsNeverSeeThrough() {
        let motion = bigOnes()
        for way in [-1, 1] as [CGFloat] {
            motion.scrollBegan()
            for frame in 1...40 {
                _ = motion.scroll(travel: CGFloat(frame) * 7.5 * way)
                _ = motion.step(1.0 / 120)
                for body in motion.physics.bodies
                where body.position.x + body.radius > 10 && body.position.x - body.radius < 392 {
                    #expect(body.opacity > 0.95)
                }
            }
        }
    }

    /// Breaks if a row let go slows down and then darts to the nearest bubble: at most it goes half as fast again as when
    /// it was let go, and it stops with a bubble at the left or the last one wholly in view.
    @Test func letGoBigBubblesGlideToOneStop() throws {
        for speed in stride(from: 240.0, through: 900, by: 60) {
            var strip = try #require(bigOnes().strip)
            strip.dragBegan()
            _ = strip.dragChanged(0.25)
            strip.dragEnded(velocity: speed / strip.travelPerBubble)
            for _ in 0..<240 {
                let before = strip.target(0).spot.x
                strip.step(1.0 / 120)
                #expect(abs(strip.target(0).spot.x - before) * 120 <= speed * 1.5)
            }
            #expect(!strip.moving)
            let first = strip.spot(0, at: 0).x - 108
            let lefts = zip(strip.order.indices, [108, 109, 116, 99, 100]).map { strip.target($0).spot.x - $1 }
            #expect(strip.atLast || lefts.contains { abs($0 - first) < 0.5 })
        }
    }

    /// Spec F3 (Tim, 2026-12-28: "it feels too easy to swipe"). Breaks if a light touch moves the big ones on: let go
    /// barely moving, the row settles back.
    @Test func aLightTouchSettlesBack() throws {
        for speed in [0.0, 100, 200] {
            var strip = try #require(bigOnes().strip)
            strip.dragBegan()
            _ = strip.dragChanged(0.1)
            strip.dragEnded(velocity: speed / strip.travelPerBubble)
            for _ in 0..<240 { strip.step(1.0 / 120) }
            #expect(strip.scroll == strip.minScroll)
        }
    }

    /// Breaks if a flick, however hard, throws the big ones past more than one: the second is then at the left. It goes
    /// there without turning back.
    @Test func aFlickGoesOneBigBubble() throws {
        for speed in [900.0, 2000, 6000] {
            var strip = try #require(bigOnes().strip)
            let left = strip.spot(0, at: 0).x - 108
            strip.dragBegan()
            _ = strip.dragChanged(0.25)
            strip.dragEnded(velocity: speed / strip.travelPerBubble)
            var furthest = strip.scroll
            for _ in 0..<240 {
                strip.step(1.0 / 120)
                furthest = max(furthest, strip.scroll)
            }
            #expect(abs(strip.target(1).spot.x - 109 - left) < 0.5)
            #expect(furthest - strip.scroll < 0.02)
        }
    }

    /// Breaks if a VoiceOver swipe, or a swipe past the end that goes on to change the day, makes the row jump.
    @Test func withNoFingerOnThemBigBubblesNeverJump() throws {
        let motion = bigOnes()
        func biggestMove(_ act: () -> Void) -> CGFloat {
            let before = motion.physics.bodies.map(\.position.x)
            act()
            return zip(before, motion.physics.bodies).map { abs($0 - $1.position.x) }.max() ?? 0
        }
        motion.scrollBegan()
        #expect(biggestMove { motion.page(by: 3) } < 1)
        for _ in 0..<240 { #expect(biggestMove { _ = motion.step(1.0 / 120) } < 20) }
        #expect(try #require(motion.strip).scroll > 1)
        motion.scrollBegan()
        _ = motion.scroll(by: 20)
        #expect(biggestMove { motion.settleStrip() } < 1)
    }

    /// Breaks if a bubble resting a little over its neighbour's words, as in the row on a short board, counts as still
    /// crossing them: the neighbour stayed see-through for 2 s after a hold (seen on film). A second after the let go,
    /// all are solid.
    @Test func aSecondAfterAHoldNoneIsSeeThrough() {
        // Their ids set the row's order, and in this one two rest that close.
        let ids = ["due-Leo", "due-Mom", "due-Sam", "due-Priya", "due-Noah", "due-June"]
        for held in ids.prefix(4) {
            for drop in [CGPoint(x: 40, y: 200), CGPoint(x: 200, y: 360), CGPoint(x: 360, y: 200)] {
                let motion = BubbleMotion()
                let short = BubbleMotion.Room(
                    spots: room.spots, entry: room.entry, width: 402, floor: 400, fullFloor: 400, inset: 0,
                    strip: CGSize(width: 402, height: 400))
                motion.layOut(ids, in: short, fresh: true, teasing: false, inPlace: true)
                for (id, radius) in zip(ids, [97, 79, 91, 80, 80, 80] as [CGFloat]) {
                    motion.setRadius(radius, for: id)
                }
                for _ in 0..<480 { _ = motion.step(1.0 / 120) }
                motion.hold(held)
                motion.move(to: drop, overAction: false)
                for _ in 0..<60 { _ = motion.step(1.0 / 120) }
                motion.hold(nil)
                for _ in 0..<120 { _ = motion.step(1.0 / 120) }
                #expect(!ids.contains { motion.physics.isFaint($0) }, "\(held) let go at \(drop)")
            }
        }
    }

    /// Breaks if a held bubble, let go while the row is still settling, vanishes instead of fading on its way home.
    @Test func letGoWhileTheRowSettlesItDoesntVanish() throws {
        let motion = bigOnes()
        motion.hold("a")
        for _ in 0..<30 { _ = motion.step(1.0 / 120) }
        motion.scrollBegan()
        _ = motion.scroll(by: 3)
        motion.scrollEnded(velocity: -360)
        motion.hold(nil)
        _ = motion.step(1.0 / 120)
        #expect(try #require(motion.physics.body("a")).opacity > 0.9)
    }

    /// Breaks if a bubble comes in see-through on a swipe right after another one was let go.
    @Test func rightAfterAHoldTheOthersComeInSolid() {
        let motion = bigOnes()
        motion.hold("a")
        for _ in 0..<30 { _ = motion.step(1.0 / 120) }
        motion.hold(nil)
        for _ in 0..<12 { _ = motion.step(1.0 / 120) }
        motion.scrollBegan()
        for frame in 1...40 {
            _ = motion.scroll(travel: CGFloat(frame) * -7.5)
            _ = motion.step(1.0 / 120)
            for body in motion.physics.bodies
            where body.id != "a" && body.position.x + body.radius > 10 && body.position.x - body.radius < 392 {
                #expect(body.opacity > 0.95)
            }
        }
    }

    /// Breaks if a row pulled past its end jumps when it's touched again before it has eased back.
    @Test func touchedAgainPastTheEndItDoesntJump() throws {
        var strip = try #require(bigOnes().strip)
        strip.dragBegan()
        _ = strip.dragChanged(strip.maxScroll + 1)
        strip.dragEnded(velocity: 0)
        strip.step(1.0 / 120)
        let caught = strip.scroll
        #expect(caught > strip.maxScroll + 0.2)
        strip.dragBegan()
        _ = strip.dragChanged(0)
        #expect(abs(strip.scroll - caught) < 0.001)
    }

    /// Breaks if the board getting shorter or taller sends the row to another bubble.
    @Test(arguments: [-60, 60] as [CGFloat]) func whenTheBoardChangesHeightTheOneAtTheLeftStays(by change: CGFloat)
        throws
    {
        var strip = try #require(board([128, 129, 120, 119, 120, 124, 121, 128]).strip)
        func leftEdge(_ k: Int) -> CGFloat { strip.target(k).spot.x - (strip.radii[strip.order[k]] ?? 0) }
        let start = leftEdge(0)
        strip = scroll(strip, by: Double((leftEdge(4) - start) / BubbleStrip.wideUnit))
        #expect(abs(leftEdge(4) - start) < 1)
        strip.zone.height += change
        #expect(abs(leftEdge(4) - start) < 1)
    }

    /// Breaks if larger text sends the row to another bubble: the one at the left stays there.
    @Test func whenTheyGrowTheOneAtTheLeftStays() throws {
        let motion = board([128, 129, 120, 119, 120, 124, 121, 128])
        func leftEdge(_ k: Int) throws -> CGFloat {
            let strip = try #require(motion.strip)
            return strip.target(k).spot.x - (motion.physics.radii[strip.order[k]] ?? 0)
        }
        let start = try leftEdge(0)
        motion.scrollBegan()
        _ = motion.scroll(by: Double((try leftEdge(4) - start) / BubbleStrip.wideUnit))
        motion.scrollEnded(velocity: 0)
        for _ in 0..<240 { _ = motion.step(1.0 / 120) }
        #expect(abs(try leftEdge(4) - start) < 1)
        for (id, radius) in motion.physics.radii { motion.setRadius(radius + 20, for: id) }
        for _ in 0..<240 { _ = motion.step(1.0 / 120) }
        #expect(abs(try leftEdge(4) - leftEdge(0)) > 200)
        #expect(abs(try leftEdge(4) - start) < 20)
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

    // MARK: Big ones, loosely scattered

    private func heights(_ motion: BubbleMotion) throws -> [CGFloat] {
        let strip = try #require(motion.strip)
        return strip.order.indices.map { strip.target($0).spot.y.rounded() }
    }

    /// Breaks if big bubbles stand in two rows again (Tim, 2026-12-28: "weirdly oriented"). Six friends due, six "Catch
    /// up" bubbles of a usual size: at most two share a height, and each is clearly above or below the one before.
    @Test func sixCatchUpBubblesDontStandInTwoRowsAndAreTheSameOnEveryLoad() throws {
        let ids = ["Leo", "Mom", "Sam", "Priya", "Noah", "June"].map { "due-\($0)" }
        func load() -> BubbleMotion {
            let motion = BubbleMotion()
            motion.layOut(ids, in: room, fresh: true, teasing: false, inPlace: false)
            for id in ids { motion.setRadius(108, for: id) }
            return motion
        }
        let motion = load()
        let first = try heights(motion)
        #expect(motion.strip?.wide == true)
        #expect(Set(first).count >= 5, "\(first)")
        for (a, b) in zip(first, first.dropFirst()) { #expect(abs(a - b) >= 30, "\(first)") }
        #expect(try heights(load()) == first)
        motion.layOut(ids, in: room, fresh: false, teasing: false, inPlace: false)
        #expect(try heights(motion) == first)
    }

    /// Breaks if the "N more" pill's number flickers while nothing moves (seen on film, 2026-12-28): the second bubble
    /// ends right at the edge, and a floating bubble measures a hair wider or narrower from one frame to the next.
    @Test func theMorePillKeepsItsNumberWhileTheyFloat() {
        let motion = BubbleMotion()
        let ids = ["Leo", "Mom", "Sam", "Priya", "Noah", "June"]
        let sizes = zip(ids, [121, 103, 122, 103, 111, 99] as [CGFloat])
        for height in stride(from: CGFloat(380), through: 400, by: 1) {
            let room = BubbleMotion.Room(
                spots: room.spots, entry: room.entry, width: 402, floor: 464, fullFloor: 464, inset: 0,
                strip: CGSize(width: 402, height: height))
            motion.layOut(ids, in: room, fresh: true, teasing: false, inPlace: false)
            for (id, radius) in sizes { motion.setRadius(radius, for: id) }
            let more = motion.strip?.more
            for (id, radius) in sizes { motion.setRadius(radius + 0.17, for: id) }
            #expect(motion.strip?.more == more)
        }
    }

    /// Breaks if a bubble measuring a hair wider or narrower as it floats swaps the layout or the pill's number: the pill
    /// flickers, and a swipe is dropped and starts over (Tim, 2026-12-28: "the bubbles are glitchy and won't move").
    /// Seven bubbles through every size around where the first four stop fitting, with a finger scrolling them.
    @Test func aSwipeHoldsWhileTheBubblesMeasureAHairWider() throws {
        let sizes: [CGFloat] = [96, 107.7, 107.7, 104.5, 104.5, 103.7, 104.5]
        let ids = sizes.indices.map { "\($0)" }
        var layouts: Set<Bool> = []
        for bigger in stride(from: CGFloat(-3), through: 3, by: 0.1) {
            let motion = BubbleMotion()
            motion.layOut(ids, in: room, fresh: true, teasing: false, inPlace: false)
            for (id, size) in zip(ids, sizes) { motion.setRadius(size + bigger, for: id) }
            let start = try #require(motion.strip)
            layouts.insert(start.wide)
            motion.scrollBegan()
            for travel in stride(from: CGFloat(-10), through: -80, by: -10) {
                _ = motion.scroll(travel: travel)
                // What a floating bubble measured in the app: a sixth of a point either way.
                let hair: CGFloat = travel.remainder(dividingBy: 20) == 0 ? 0 : 1.0 / 6
                for (id, size) in zip(ids, sizes) { motion.setRadius(size + bigger + hair, for: id) }
                #expect(motion.strip?.more == start.more)
            }
            let now = try #require(motion.strip)
            #expect(now.wide == start.wide && now.dragging)
            #expect(abs(now.scroll - start.scroll - 80 / start.travelPerBubble) < 0.001)
        }
        #expect(layouts == [true, false])
    }

    /// Breaks if the hint nudges a bubble that's already in view, its edge only trimmed, and the one peeking in stays
    /// still (from /code-review). The one that nudges is the first the pill counts.
    @Test func theHintNudgesTheOnePeekingIn() {
        for height in stride(from: CGFloat(380), through: 400, by: 1) {
            var strip = BubbleStrip(zone: CGSize(width: 402, height: height), wide: true)
            let ids = ["Leo", "Mom", "Sam", "Priya", "Noah", "June"]
            strip.radii = Dictionary(uniqueKeysWithValues: zip(ids, [121, 103, 122, 103, 111, 99]))
            strip.set(ids, glideToStart: false)
            strip.teasing = true
            for _ in 0..<48 { strip.step(1.0 / 120) }
            let nudged = ids.indices.filter { strip.target($0).spot.x < strip.spot($0, at: 0).x - 10 }
            #expect(nudged == [ids.count - strip.more])
        }
    }

    /// Breaks if scattering puts a bubble over another, under the day strip or over the pill, leaves the first one cut
    /// off at the edge, or leaves nothing cut by the edge to say there's more. Short, usual and longest words, one bubble to
    /// ten. A smaller phone draws this same board smaller, so its width is this one.
    @Test(arguments: [[86, 95, 90], [108, 99, 121], [123, 128, 126]] as [[CGFloat]], [1, 2, 3, 4, 5, 6, 10])
    func scatteredTheyStayApartAndOnTheBoard(sizes: [CGFloat], count: Int) {
        for day in 0..<40 {
            var strip = BubbleStrip(zone: CGSize(width: 402, height: 400), wide: true)
            let ids = (0..<count).map { "\(day)-\($0)" }
            let radii = ids.indices.map { sizes[$0 % 3] }
            strip.radii = Dictionary(uniqueKeysWithValues: zip(ids, radii))
            strip.set(ids, glideToStart: false)
            let spots = ids.indices.map { strip.target($0).spot }
            for i in ids.indices {
                #expect(spots[i].y - radii[i] >= NudgeMotion.Bubbles.floatHeight - 0.01)
                #expect(spots[i].y + radii[i] <= 400 - NudgeMotion.Bubbles.floatHeight + 0.01)
                for j in ids.indices where j > i {
                    let apart = hypot(spots[i].x - spots[j].x, spots[i].y - spots[j].y)
                    #expect(apart >= radii[i] + radii[j] - 0.01)
                }
            }
            #expect(spots[0].x - radii[0] >= BubbleStrip.margin && spots[0].x + radii[0] <= 402)
            let isCut = ids.indices.contains { spots[$0].x - radii[$0] <= 402 - 20 && spots[$0].x + radii[$0] > 402 }
            #expect(isCut || spots.indices.allSatisfy { spots[$0].x + radii[$0] <= 402 })
            let end = scroll(strip, by: 20).target(count - 1).spot.x
            #expect(end - radii[count - 1] >= 0 && end + radii[count - 1] <= 402)
        }
    }
}
