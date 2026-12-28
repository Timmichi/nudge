import CoreGraphics
import NudgeUI
import Testing

@testable import Nudge

/// Today's bubbles always settle round the middle of the clear space, whatever their sizes, and centre themselves again
/// when one comes or goes (spec, Today; Tim, 2026-12-23: "it should always gravitate towards the middle").
struct BubbleMiddleTests {
    /// Halfway from the day strip's buttons to the reminders tray, on the 402 × 478 pt board: it starts 22 pt below the
    /// buttons and the floor is 22 pt above the tray.
    private let middle = CGPoint(x: 201, y: 232)
    private let ids = ["basketball", "run", "birthday", "job"]
    /// The sample Today's first four, which rest pressed together, and four small ones that don't touch.
    private static let sizes: [[CGFloat]] = [[89, 72, 99, 107], [60, 75, 62, 70]]

    private func arrange(_ physics: inout BubblePhysics, _ ids: [String], _ sizes: [CGFloat], inPlace: Bool = false) {
        physics.arrange(
            ids, on: TodayView.spots, entry: CGPoint(x: 482, y: 239), floor: 464, width: 402, inPlace: inPlace)
        for id in ids { physics.setRadius(sizes[self.ids.firstIndex(of: id)!], for: id) }
    }

    /// The middle of the box round all the bubbles, as big as they're drawn at rest.
    private func centre(_ physics: BubblePhysics) -> CGPoint {
        let box = physics.bodies.map {
            CGRect(origin: $0.position, size: .zero).insetBy(dx: -$0.radius, dy: -$0.radius)
        }.reduce(CGRect.null) { $0.union($1) }
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// The biggest jolt over `seconds`: how much further, or the other way, any bubble goes in one frame than in the
    /// frame before. A glide speeds up by under 1 pt a frame, even across the whole board; a jump is one big step. The
    /// held one stops under the finger at once, so it isn't counted.
    private func biggestJolt(_ physics: inout BubblePhysics, seconds: Double) -> CGFloat {
        var biggest: CGFloat = 0
        var last = Dictionary(
            uniqueKeysWithValues: physics.bodies.map {
                ($0.id, CGVector(dx: $0.velocity.dx / 120, dy: $0.velocity.dy / 120))
            })
        for _ in 0..<Int(seconds * 120) {
            let before = Dictionary(uniqueKeysWithValues: physics.bodies.map { ($0.id, $0.position) })
            _ = physics.step(1.0 / 120)
            for body in physics.bodies where body.id != physics.held {
                let from = before[body.id]!
                let went = CGVector(dx: body.position.x - from.x, dy: body.position.y - from.y)
                let was = last[body.id] ?? .zero
                biggest = max(biggest, hypot(went.dx - was.dx, went.dy - was.dy))
                last[body.id] = went
            }
        }
        return biggest
    }

    /// Breaks if the bubbles rest on their spots instead of as one group in the middle: three small ones would sit
    /// about 75 pt too high, with the lower board empty. With Reduce Motion they go straight there and stay.
    @Test(arguments: 1...4, sizes)
    func theGroupRestsInTheMiddle(count: Int, sizes: [CGFloat]) {
        var moving = BubblePhysics()
        arrange(&moving, Array(ids.prefix(count)), sizes)
        _ = biggestJolt(&moving, seconds: 5)
        // Each floats a little, out of step with the others.
        #expect(abs(centre(moving).x - middle.x) <= NudgeMotion.Bubbles.floatWidth + 1)
        #expect(abs(centre(moving).y - middle.y) <= NudgeMotion.Bubbles.floatHeight + 1)

        var still = BubblePhysics()
        still.still = true
        arrange(&still, Array(ids.prefix(count)), sizes)
        #expect(still.step(1.0 / 120) == .none)
        #expect(abs(centre(still).x - middle.x) <= 1)
        #expect(abs(centre(still).y - middle.y) <= 1)
    }

    /// Breaks if a bubble coming or going leaves the group off the middle, or makes it jump back instead of glide.
    @Test(arguments: sizes)
    func whenOneComesOrGoesTheGroupGlidesBackToTheMiddle(sizes: [CGFloat]) {
        var physics = BubblePhysics()
        let boards = [
            ids, ["basketball", "birthday", "job"], ["birthday", "job"], ["job"], ["birthday", "job"],
            ["run", "birthday", "job"], ids,
        ]
        for board in boards {
            arrange(&physics, board, sizes)
            #expect(biggestJolt(&physics, seconds: 5) < 2, "\(board) jumped")
            #expect(abs(centre(physics).x - middle.x) <= NudgeMotion.Bubbles.floatWidth + 1, "\(board)")
            #expect(abs(centre(physics).y - middle.y) <= NudgeMotion.Bubbles.floatHeight + 1, "\(board)")
        }
    }

    /// Breaks if a new bubble shows on its spot and then slides to the middle with the rest: on a fresh board each one
    /// is where it rests from the first frame it can be seen.
    @Test(arguments: sizes)
    func aBubbleNobodyHasSeenYetStartsInPlace(sizes: [CGFloat]) {
        var physics = BubblePhysics()
        arrange(&physics, ids, sizes)
        let first = physics.bodies.map(\.position)
        _ = biggestJolt(&physics, seconds: 5)
        let float = hypot(NudgeMotion.Bubbles.floatHeight, NudgeMotion.Bubbles.floatWidth)
        for (from, body) in zip(first, physics.bodies) {
            #expect(hypot(body.position.x - from.x, body.position.y - from.y) <= float + 2, "\(body.id) slid")
        }
    }

    /// Breaks if a bubble measured a moment later (a longer title, larger text) leaves the group off the middle.
    @Test func aBubbleThatGrowsMovesTheGroupBackToTheMiddle() {
        var physics = BubblePhysics()
        arrange(&physics, ids, [60, 75, 62, 70])
        _ = biggestJolt(&physics, seconds: 5)
        physics.setRadius(100, for: "job")
        #expect(biggestJolt(&physics, seconds: 5) < 2)
        #expect(abs(centre(physics).y - middle.y) <= NudgeMotion.Bubbles.floatHeight + 1)
    }

    /// Breaks if a bubble resting against the top jumps down when it grows.
    @Test func aBubbleThatGrowsAtTheTopGlidesDown() {
        var physics = BubblePhysics()
        arrange(&physics, ids, [60, 75, 62, 70])
        _ = biggestJolt(&physics, seconds: 5)
        physics.setRadius(100, for: "run")
        #expect(biggestJolt(&physics, seconds: 5) < 2)
    }

    /// Breaks if a bubble that leaves and comes straight back (its save failed) counts as not measured, which would
    /// stop the whole group from centring: its view is still there, so it isn't measured again.
    @Test func oneThatComesStraightBackIsStillMeasured() {
        var physics = BubblePhysics()
        arrange(&physics, ids, Self.sizes[0])
        for board in [["basketball", "run", "birthday"], ids] {
            physics.arrange(board, on: TodayView.spots, entry: CGPoint(x: 482, y: 239), floor: 464, width: 402)
        }
        _ = biggestJolt(&physics, seconds: 5)
        #expect(physics.body("job")?.radius == 107)
        #expect(abs(centre(physics).y - middle.y) <= NudgeMotion.Bubbles.floatHeight + 1)
    }

    /// Breaks if the hint ending while a bubble is held (the floor drops, and the group's middle with it) leaves the
    /// bubbles off the middle after the let go.
    @Test(arguments: sizes)
    func aHoldWhileTheHintEndsStillEndsInTheMiddle(sizes: [CGFloat]) {
        var physics = BubblePhysics()
        physics.arrange(ids, on: TodayView.spots, entry: CGPoint(x: 482, y: 239), floor: 411, width: 402)
        for (id, radius) in zip(ids, sizes) { physics.setRadius(radius, for: id) }
        _ = biggestJolt(&physics, seconds: 5)
        physics.hold("job", radius: 55)
        physics.heldPoint = CGPoint(x: 120, y: 120)
        _ = biggestJolt(&physics, seconds: 1)
        arrange(&physics, ids, sizes)
        _ = biggestJolt(&physics, seconds: 1)
        physics.hold(nil)
        #expect(biggestJolt(&physics, seconds: 5) < 2)
        #expect(abs(centre(physics).x - middle.x) <= 2)
        #expect(abs(centre(physics).y - middle.y) <= NudgeMotion.Bubbles.floatHeight + 1)
    }

    /// Breaks if a bubble lifted while the rest pass through each other on their way makes them push at full strength
    /// at once: one was thrown over 70 pt in a frame.
    @Test(arguments: sizes, ["birthday", "job"])
    func liftingOneMidGlideThrowsNothing(sizes: [CGFloat], lifted: String) {
        var physics = BubblePhysics()
        arrange(&physics, ids, sizes)
        _ = biggestJolt(&physics, seconds: 4)
        arrange(&physics, ["run", "birthday", "job"], sizes)
        _ = biggestJolt(&physics, seconds: 0.2)
        physics.hold(lifted, radius: 55)
        #expect(biggestJolt(&physics, seconds: 1) < 4)
    }

    /// Breaks if five or more sit above the middle: the strip's two rows were 33% of its height above the middle and
    /// 24% below. Four small bubbles of one size leave as much room above them as below.
    @Test func theStripSitsInTheMiddleToo() {
        var strip = BubbleStrip(zone: CGSize(width: 402, height: 404))
        strip.set(["a", "b", "c", "d", "e", "f"], glideToStart: false)
        let edges = (0..<4).map { strip.target($0) }.map {
            (top: $0.spot.y - 65 * $0.size, end: $0.spot.y + 65 * $0.size)
        }
        let above = edges.map(\.top).min()!
        let below = 404 - edges.map(\.end).max()!
        #expect(abs(above - below) <= 2, "\(above) above, \(below) below")
    }

    /// Breaks if going from the strip to the cluster or back moves a bubble in one frame: the strip ends 60 pt higher,
    /// for its "N more" line, so the cluster's lowest bubble was lifted there at once when a fifth came.
    @Test(arguments: sizes)
    func fiveToFourAndBackGlides(sizes: [CGFloat]) {
        var strip = BubbleStrip(zone: CGSize(width: 402, height: 404))
        strip.set(BubbleStrip.firstOrder(ids + ["offer"]), glideToStart: false)
        let targets = strip.order.indices.map { strip.target($0) }
        func five(_ physics: inout BubblePhysics) {
            physics.arrange(
                strip.order, on: targets.map(\.spot), entry: CGPoint(x: 482, y: 239), floor: 404, inOrder: true)
            physics.follow(Dictionary(uniqueKeysWithValues: zip(strip.order, targets)))
            for (id, radius) in zip(ids + ["offer"], sizes + [70]) { physics.setRadius(radius, for: id) }
        }
        var physics = BubblePhysics()
        five(&physics)
        _ = biggestJolt(&physics, seconds: 5)
        arrange(&physics, ids, sizes)
        #expect(biggestJolt(&physics, seconds: 5) < 2)
        #expect(abs(centre(physics).y - middle.y) <= NudgeMotion.Bubbles.floatHeight + 1)
        five(&physics)
        // Two that cross bump by up to 2.9, depending on where their floats are as the fifth comes.
        #expect(biggestJolt(&physics, seconds: 5) < 3)
        #expect(physics.bodies.allSatisfy { $0.position.y + $0.radius * $0.scale <= 404.5 })
    }
}
