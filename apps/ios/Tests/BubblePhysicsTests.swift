import CoreGraphics
import NudgeUI
import Testing

@testable import Nudge

/// Today's bubbles move with soft physics (spec F3): they drift toward their place, push each other gently apart, and
/// when one leaves, the most important takes the first spot and each of the rest the nearest open one.
struct BubblePhysicsTests {
    /// Five spots on the 402 × 478 pt board, most prominent first (Today's four, and one low on the right).
    private let spots = [
        CGPoint(x: 100, y: 100), CGPoint(x: 258, y: 300), CGPoint(x: 88, y: 330), CGPoint(x: 300, y: 104),
        CGPoint(x: 378, y: 440),
    ]
    private let entry = CGPoint(x: 482, y: 239)

    private func positions(_ physics: BubblePhysics) -> [String: CGPoint] {
        Dictionary(uniqueKeysWithValues: physics.bodies.map { ($0.id, $0.position) })
    }

    /// Breaks if the floor goes (spec F3: bubbles never go under the reminders tray): the lowest spot, 440 on the
    /// 478 pt board, would hang a big bubble's bottom half below the board, into the tray. The board scales as one to
    /// fit the space above the tray on every phone, so its points, and this check, hold on the smallest iPhone too.
    /// Five big bubbles (95 pt radius: a three-line title with a note), drifting for 20 s: no bottom edge ever passes
    /// the floor, 8 pt above the tray.
    @Test func noBubbleEverGoesBelowTheTray() {
        var physics = BubblePhysics()
        let floor: CGFloat = 478 - 8
        let ids = ["a", "b", "c", "d", "e"]
        physics.arrange(ids, on: spots, entry: entry, floor: floor)
        for id in ids { physics.setRadius(95, for: id) }
        var lowest: CGFloat = 0
        var highest: CGFloat = 478
        for _ in 0..<(20 * 60) {
            _ = physics.step(1.0 / 60)
            lowest = max(lowest, physics.bodies.map { $0.position.y + $0.radius * $0.scale }.max() ?? 0)
            highest = min(highest, physics.bodies.map { $0.position.y - $0.radius * $0.scale }.min() ?? 0)
        }
        #expect(lowest <= floor)
        // Crowded off the floor, none is pushed out of the top either, where the day strip would cut it off.
        #expect(highest >= 0)
    }

    /// Breaks if Reduce Motion lifts the lowest bubble off the tray without pushing it clear of its neighbour: five
    /// 90 pt bubbles, the lowest raised from 440 to 380, would sit 144 pt from the one at (258, 300), over its words.
    /// Pushed apart, every two are at least as far apart as the moving board keeps them (`pushTo` of their radii).
    @Test func withReduceMotionARaisedBubbleIsPushedClearOfItsNeighbours() {
        var physics = BubblePhysics()
        physics.still = true
        let ids = ["a", "b", "c", "d", "e"]
        physics.arrange(ids, on: spots, entry: entry, floor: 470)
        for id in ids { physics.setRadius(90, for: id) }
        _ = physics.step(1.0 / 60)
        let bodies = physics.bodies
        for i in bodies.indices {
            for j in bodies.indices where j > i {
                let distance = hypot(
                    bodies[j].position.x - bodies[i].position.x, bodies[j].position.y - bodies[i].position.y)
                #expect(distance >= 180 * NudgeMotion.Bubbles.pushTo - 1)
            }
            #expect(bodies[i].position.y + 90 <= 470)
        }
    }

    /// Breaks if the top bound catches the bubble just let go: dropped near the top, it would jump down to the top bound
    /// in one frame instead of springing back to its spot.
    @Test func letGoHighItSpringsBackInsteadOfJumping() {
        var physics = BubblePhysics()
        physics.arrange(["a"], on: [CGPoint(x: 200, y: 300)], entry: entry, floor: 470)
        physics.setRadius(80, for: "a")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("a")
        physics.heldPoint = CGPoint(x: 200, y: 10)
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        _ = physics.step(1.0 / 60)
        // One frame of the spring moves it a few points, not the 70 down to the top bound.
        #expect(physics.bodies[0].position.y < 20)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        #expect(physics.bodies[0].position.y - 80 >= 0)
    }

    /// Breaks if the floor catches the bubble just let go: dropped low, it would jump up to the floor in one frame
    /// instead of springing back (spec F6: let go and it springs back to its spot).
    @Test func letGoLowItSpringsBackInsteadOfJumping() {
        var physics = BubblePhysics()
        physics.arrange(["a"], on: [CGPoint(x: 200, y: 300)], entry: entry, floor: 470)
        physics.setRadius(80, for: "a")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("a")
        physics.heldPoint = CGPoint(x: 200, y: 430)
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        _ = physics.step(1.0 / 60)
        // One frame of the spring moves it a few points, not the 40 to the floor.
        #expect(physics.bodies[0].position.y > 420)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        #expect(physics.bodies[0].position.y + 80 <= 470)
    }

    /// Breaks if Reduce Motion skips the floor: a still bubble sits right on its spot, the lowest one half under the
    /// tray.
    @Test func withReduceMotionNoBubbleGoesBelowTheTray() {
        var physics = BubblePhysics()
        physics.still = true
        let ids = ["a", "b", "c", "d", "e"]
        physics.arrange(ids, on: spots, entry: entry, floor: 470)
        for id in ids { physics.setRadius(95, for: id) }
        _ = physics.step(1.0 / 60)
        #expect(physics.bodies.allSatisfy { $0.position.y + $0.radius <= 470 })
    }

    /// Breaks if a bubble let go with Reduce Motion skips the floor (CodeRabbit on #263): nothing springs then, so the
    /// floor has to hold it at once, or the push from its neighbours leaves the fifth 95 pt bubble half under the tray.
    @Test func withReduceMotionABubbleLetGoStaysAboveTheTray() {
        var physics = BubblePhysics()
        physics.still = true
        let ids = ["a", "b", "c", "d", "e"]
        physics.arrange(ids, on: spots, entry: entry, floor: 470)
        for id in ids { physics.setRadius(95, for: id) }
        _ = physics.step(1.0 / 60)
        physics.hold("e")
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        _ = physics.step(1.0 / 60)
        #expect(physics.bodies.allSatisfy { $0.position.y + $0.radius <= 470 + 0.01 })
    }

    /// Breaks if a crowded bubble let go low never comes back above the tray (CodeRabbit on #263): its neighbours keep
    /// it below the floor, so it would keep springing forever. Five 95 pt bubbles, the lowest let go at (378, 430): it
    /// springs for a moment, then the floor holds it.
    @Test func aCrowdedBubbleLetGoLowEndsAboveTheTray() {
        var physics = BubblePhysics()
        let ids = ["a", "b", "c", "d", "e"]
        physics.arrange(ids, on: spots, entry: entry, floor: 470)
        for id in ids { physics.setRadius(95, for: id) }
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("e")
        physics.heldPoint = CGPoint(x: 378, y: 430)
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        #expect(physics.bodies.allSatisfy { $0.position.y + $0.radius * $0.scale <= 470 + 0.01 })
    }

    /// Breaks if a neighbour the held bubble pushed off the top jumps back onto the board when it's let go (CodeRabbit
    /// on #263): it springs back like the one let go.
    @Test func aNeighbourPushedOffTheTopSpringsBackToo() {
        var physics = BubblePhysics()
        physics.arrange(["a", "b"], on: [spots[0], spots[1]], entry: entry, floor: 470)
        physics.setRadius(95, for: "a")
        physics.setRadius(95, for: "b")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("b")
        physics.heldPoint = CGPoint(x: 100, y: 120)
        for _ in 0..<60 { _ = physics.step(1.0 / 60) }
        let pushed = physics.bodies.first { $0.id == "a" }!.position.y
        #expect(pushed < 95 * NudgeMotion.Hold.stagedScale)
        physics.hold(nil)
        _ = physics.step(1.0 / 60)
        // One frame of the spring moves it a few points, not all the way down to the top bound.
        #expect(physics.bodies.first { $0.id == "a" }!.position.y - pushed < 20)
        for _ in 0..<180 { _ = physics.step(1.0 / 60) }
        let a = physics.bodies.first { $0.id == "a" }!
        #expect(a.position.y - a.radius * a.scale >= -0.01)
    }

    /// Breaks if a bubble answered just after it was let go leaves its spring-back timer behind (CodeRabbit on #263):
    /// with each drop the timers would pile up, and every frame would count them all down.
    @Test func aBubbleThatLeavesTakesItsSpringBackWithIt() {
        var physics = BubblePhysics()
        physics.arrange(["a", "b"], on: [spots[0], spots[1]], entry: entry, floor: 470)
        physics.setRadius(50, for: "a")
        physics.setRadius(50, for: "b")
        _ = physics.step(1.0 / 60)
        physics.hold("a")
        physics.heldPoint = CGPoint(x: 300, y: 440)
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        physics.arrange(["b"], on: [spots[0], spots[1]], entry: entry, floor: 470)
        #expect(physics.returning["a"] == nil)
    }

    /// Breaks if the push between overlapping bubbles is dropped: two whose spots are 10 pt apart would sit on top of
    /// each other.
    @Test func overlappingBubblesPushApart() {
        var physics = BubblePhysics()
        let near = [CGPoint(x: 200, y: 200), CGPoint(x: 210, y: 200)]
        physics.arrange(["a", "b"], on: near, entry: entry)
        physics.setRadius(50, for: "a")
        physics.setRadius(50, for: "b")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        let a = positions(physics)["a"]!
        let b = positions(physics)["b"]!
        // 100 pt wide each: at most a slight overlap, never sitting on top of each other.
        #expect(hypot(b.x - a.x, b.y - a.y) > 80)
    }

    /// Breaks if the push leaves the speed the spring builds up against it: two bubbles resting pressed together
    /// would keep the board at full frame rate, never dropping to 30 fps for floating.
    @Test func bubblesRestingPressedTogetherOnlyFloat() {
        var physics = BubblePhysics()
        physics.arrange(["a", "b"], on: [CGPoint(x: 200, y: 200), CGPoint(x: 290, y: 200)], entry: entry)
        physics.setRadius(50, for: "a")
        physics.setRadius(50, for: "b")
        for _ in 0..<300 { _ = physics.step(1.0 / 60) }
        #expect(physics.step(1.0 / 60) == .float)
    }

    /// Breaks if new bubbles are placed by nearness among themselves: they all come from the same place, so only the
    /// server's order may decide (spec F3: the top rank gets the first spot, the lowest peeks off the edge).
    @Test func newBubblesTakeTheSpotsInOrder() {
        var physics = BubblePhysics()
        physics.still = true
        physics.arrange(["a", "b", "c", "d", "e"], on: spots, entry: entry)
        _ = physics.step(1.0 / 60)
        #expect(physics.bodies.map(\.position) == spots)
    }

    /// Breaks if spots are handed out by order instead of by nearness: when B leaves, C and D would each slide up a
    /// spot and E jump across the board. Worked by hand: keeping C and D and bringing E to B's spot moves 184 pt in
    /// all (squared, 34,000); sliding each up one moves far more (244,800).
    @Test func whenOneLeavesTheRestTakeTheNearestOpenSpot() {
        var physics = BubblePhysics()
        physics.still = true
        physics.arrange(["a", "b", "c", "d", "e"], on: spots, entry: entry)
        physics.arrange(["a", "c", "d", "e"], on: spots, entry: entry)
        _ = physics.step(1.0 / 60)
        let now = positions(physics)
        #expect(now["a"] == spots[0])
        #expect(now["c"] == spots[2])
        #expect(now["d"] == spots[3])
        // The one that peeked in off the edge comes into the spot B left.
        #expect(now["e"] == spots[1])
    }

    /// Breaks if the first spot stops going to the most important bubble once the top one leaves.
    @Test func theMostImportantTakesTheFirstSpot() {
        var physics = BubblePhysics()
        physics.still = true
        physics.arrange(["a", "b", "c", "d", "e"], on: spots, entry: entry)
        physics.arrange(["b", "c", "d", "e"], on: spots, entry: entry)
        _ = physics.step(1.0 / 60)
        let now = positions(physics)
        #expect(now["b"] == spots[0])
        #expect(now["c"] == spots[2])
        #expect(now["d"] == spots[3])
    }

    /// Breaks if the bob or the spring still runs with Reduce Motion on: bubbles sit exactly on their spots.
    @Test func reduceMotionHoldsBubblesStill() {
        var physics = BubblePhysics()
        physics.still = true
        physics.arrange(["a", "b"], on: spots, entry: entry)
        for _ in 0..<90 { #expect(physics.step(1.0 / 60) == .none) }
        #expect(positions(physics) == ["a": spots[0], "b": spots[1]])
    }

    // MARK: Holding (spec F6)

    /// Breaks if the held bubble is pushed like any other: a neighbour it's dragged into would shove it out from under
    /// the finger, instead of being pushed off it.
    @Test func theHeldBubbleIsSolid() {
        var physics = BubblePhysics()
        physics.arrange(["a", "b"], on: [CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)], entry: entry)
        physics.setRadius(50, for: "a")
        physics.setRadius(50, for: "b")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("a")
        // Dragged right onto B's spot (B rises to 0.72 of its height while A is held, so meet it there).
        physics.heldPoint = CGPoint(x: 300, y: 150)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        let a = positions(physics)["a"]!
        let b = positions(physics)["b"]!
        #expect(a == CGPoint(x: 300, y: 150))
        // A lifted is 54 pt across its radius (50 × 1.08); B staged is 39 (50 × 0.78): pushed at least most of that.
        #expect(hypot(b.x - a.x, b.y - a.y) > 80)
    }

    /// Breaks if a held bubble pushes the others by its own size when it's drawn at the held size (a small bubble held
    /// would slide over its neighbours): held at radius 100, it keeps B well past its own 54.
    @Test func theHeldBubblePushesAsFarAsItIsDrawn() {
        var physics = BubblePhysics()
        physics.arrange(["a", "b"], on: [CGPoint(x: 100, y: 200), CGPoint(x: 300, y: 200)], entry: entry)
        physics.setRadius(50, for: "a")
        physics.setRadius(50, for: "b")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("a", radius: 100)
        physics.heldPoint = CGPoint(x: 300, y: 150)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        let a = positions(physics)["a"]!
        let b = positions(physics)["b"]!
        // 100 × 1.08 lifted, plus B staged at 39: pushed most of the 147.
        #expect(hypot(b.x - a.x, b.y - a.y) > 130)
    }

    /// Breaks if the others stop making room while one is held: the spec has them shrink and rise (to 0.78 of their
    /// size and 0.72 of their height, the prototype's numbers), leaving the lower board for the friend and the actions.
    @Test func theOthersShrinkAndRiseWhileOneIsHeld() {
        var physics = BubblePhysics()
        physics.still = true
        physics.arrange(["a", "b"], on: spots, entry: entry)
        physics.hold("a")
        _ = physics.step(1.0 / 60)
        let b = physics.body("b")!
        #expect(b.position == CGPoint(x: 258, y: 300 * 0.72))
        #expect(b.scale == 0.78)
    }

    /// Breaks if letting go leaves the bubble where it was dropped, or snaps it home with no spring: let go anywhere
    /// that isn't an action and it springs back to its spot.
    @Test func letGoAndItSpringsBack() {
        var physics = BubblePhysics()
        physics.arrange(["a"], on: spots, entry: entry)
        physics.setRadius(50, for: "a")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("a")
        physics.heldPoint = CGPoint(x: 300, y: 400)
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        _ = physics.step(1.0 / 60)
        // Not home at once: it springs.
        #expect(positions(physics)["a"]!.y > 300)
        for _ in 0..<300 { _ = physics.step(1.0 / 60) }
        let a = positions(physics)["a"]!
        // Home, within its float.
        #expect(hypot(a.x - 100, a.y - 100) < NudgeMotion.Bubbles.floatHeight + 1)
    }

    /// Breaks if four or fewer bubbles go back to a first spot at the top left, or the board's sides stop holding them:
    /// a lone big bubble (Tim, 2026-12-14, a 110 pt rhythm nudge with a two-line title) sat at the top left with its
    /// left part cut off by the screen's edge. Spec F3: "a still cluster with the most important in the middle". With 1
    /// to 4 bubbles, big and small, drifting for 10 s: every bubble stays wholly on the 402 pt wide board, between its
    /// top and the floor, and a lone one stays in the middle, within its float.
    /// The middle changed on 2026-12-23, which Tim approved: it was the board's (239), and is now halfway down to the
    /// floor (232), which is as far above the reminders tray as the board's top is below the day strip.
    @Test(arguments: [80, 110] as [CGFloat], [14, 67] as [CGFloat])
    func aClusterSitsWhollyOnTheBoardWithTheFirstInTheMiddle(radius: CGFloat, under: CGFloat) {
        let board = TodayView.board
        let floor = board.height - under
        for count in 1...4 {
            var physics = BubblePhysics()
            let ids = (0..<count).map { "b\($0)" }
            physics.arrange(
                ids, on: TodayView.spots, entry: CGPoint(x: board.width * 1.2, y: board.height / 2), floor: floor,
                width: board.width)
            for id in ids { physics.setRadius(radius, for: id) }
            // Grown in and settled first.
            for _ in 0..<(3 * 60) { _ = physics.step(1.0 / 60) }
            for _ in 0..<(10 * 60) {
                _ = physics.step(1.0 / 60)
                for b in physics.bodies {
                    #expect(b.position.x - b.radius >= -0.5, "\(count) bubbles: \(b.id) cut off on the left")
                    #expect(
                        b.position.x + b.radius <= board.width + 0.5, "\(count) bubbles: \(b.id) cut off on the right")
                    #expect(b.position.y - b.radius >= -0.5, "\(count) bubbles: \(b.id) under the strip")
                    #expect(b.position.y + b.radius <= floor + 0.5, "\(count) bubbles: \(b.id) under the tray")
                }
                if count == 1, let lone = physics.bodies.first {
                    let off = hypot(lone.position.x - board.width / 2, lone.position.y - floor / 2)
                    #expect(off <= NudgeMotion.Bubbles.floatHeight + 1)
                }
            }
        }
    }

    /// Breaks if a bubble let go past a side of the board jumps onto it in one frame instead of springing there (from
    /// /code-review): let go with its centre 20 pt from the left edge, an 80 pt bubble is still near there a frame later,
    /// and wholly on the board a second later.
    @Test func letGoPastASideItSpringsBackOn() {
        var physics = BubblePhysics()
        let board = TodayView.board
        physics.arrange(["a"], on: TodayView.spots, entry: .zero, floor: board.height - 8, width: board.width)
        physics.setRadius(80, for: "a")
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("a")
        physics.heldPoint = CGPoint(x: 20, y: 239)
        _ = physics.step(1.0 / 60)
        physics.hold(nil)
        _ = physics.step(1.0 / 60)
        #expect(positions(physics)["a"]!.x < 40)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        #expect(positions(physics)["a"]!.x >= 79.5)
    }

    // MARK: Dropping on an action (spec F6)

    /// A just-in-time nudge's pills as the hold stage draws them on a 402 pt wide stage: Did it high on the right, Promise
    /// lower on the right, Skip tucked against the left edge at the same height.
    private let pills: [HoldAction: CGRect] = [
        .didIt: CGRect(x: 290, y: 117, width: 96, height: 30),
        .promise: CGRect(x: 276, y: 240, width: 110, height: 30),
        .skip: CGRect(x: 0, y: 240, width: 120, height: 30),
    ]

    /// Breaks if an action goes live with the finger beside its pill rather than on it (Tim, 2026-12-14: the bubble sat
    /// between the left pill and Promise, clearly off the Promise pill, and the top already said "Let go: promise"). Inside a
    /// pill, or within the 12 pt slack round it, is that action; anywhere else, nothing.
    @Test func onlyAFingerOnAPillPicksItsAction() {
        // On each pill.
        #expect(HoldAction.over(CGPoint(x: 338, y: 132), pills: pills) == .didIt)
        #expect(HoldAction.over(CGPoint(x: 331, y: 255), pills: pills) == .promise)
        #expect(HoldAction.over(CGPoint(x: 60, y: 255), pills: pills) == .skip)
        // Just inside the slack round a pill, and just outside it.
        #expect(HoldAction.over(CGPoint(x: 265, y: 255), pills: pills) == .promise)
        #expect(HoldAction.over(CGPoint(x: 263, y: 255), pills: pills) == nil)
        #expect(HoldAction.over(CGPoint(x: 338, y: 158), pills: pills) == .didIt)
        #expect(HoldAction.over(CGPoint(x: 338, y: 160), pills: pills) == nil)
        #expect(HoldAction.over(CGPoint(x: 131, y: 255), pills: pills) == .skip)
        #expect(HoldAction.over(CGPoint(x: 133, y: 255), pills: pills) == nil)
        // Between Skip and Promise, 36 pt short of the Promise pill: nothing (the old 112 pt reach said Promise).
        #expect(HoldAction.over(CGPoint(x: 240, y: 255), pills: pills) == nil)
        // Between Did it and Promise, off both.
        #expect(HoldAction.over(CGPoint(x: 331, y: 200), pills: pills) == nil)
        // The middle of the stage.
        #expect(HoldAction.over(CGPoint(x: 200, y: 400), pills: pills) == nil)
    }

    /// Breaks if a nudge offers a promise's actions or the other way round: a nudge has Did it and Promise (spec F6),
    /// a promise's no is Call it off, a nudge's is Skip, and "Catch up with Leo" has no way to set it aside (specs/
    /// 008-stars-streak: no Skip and no Not today).
    @Test func eachKindGetsItsOwnActions() {
        #expect(HoldAction.actions(for: .rhythm) == [.didIt, .promise])
        #expect(HoldAction.actions(for: .justInTime) == [.didIt, .promise, .skip])
        #expect(HoldAction.actions(for: .promise) == [.showedUp, .showUpNow, .callOff])
    }

    /// Breaks if a bubble lifted already on an action acts at once: the spec has nothing happen until it's stayed
    /// there 0.3 s; then it's live.
    @Test func liftedOnAnActionItWaitsFirst() {
        var arming = HoldArming()
        let first = arming.move(over: .didIt)
        #expect(first.live == nil)
        #expect(first.startWait)
        let waited = arming.waited(on: .didIt)
        #expect(waited)
        let live = arming.move(over: .didIt).live
        #expect(live == .didIt)
    }

    /// Breaks if moving off the action doesn't cancel the wait, or if actions stay dead after the bubble has been
    /// clear of them: once clear, the next action is live at once.
    @Test func clearOfTheActionsTheyAreLiveAtOnce() {
        var arming = HoldArming()
        _ = arming.move(over: .didIt)
        let off = arming.move(over: nil).live
        #expect(off == nil)
        // The wait started on the lift is over, but the bubble moved off: nothing goes live by itself.
        let waited = arming.waited(on: .didIt)
        #expect(!waited)
        let live = arming.move(over: .skip).live
        #expect(live == .skip)
    }

    /// Breaks if a shift moves where the bubbles are but not where they rest (CodeRabbit on #276): when the strip turns
    /// back into a cluster the board's points start elsewhere, and every bubble would slide 50 pt sideways at once.
    @Test func aShiftMovesEachBubbleAndItsSpotTogether() {
        var physics = BubblePhysics()
        physics.still = true
        physics.arrange(["a", "b"], on: spots, entry: entry)
        let before = positions(physics)
        physics.shift(by: -50)
        _ = physics.step(1.0 / 60)
        for body in physics.bodies {
            #expect(body.position.x == (before[body.id]?.x ?? 0) - 50)
            #expect(body.spot.x == body.position.x)
        }
    }

    /// Breaks if a held bubble fades with the strip (CodeRabbit on #276): new bubbles arriving while it's held glide the
    /// strip back to the start, which puts the held one past the end, and it would fade away under the finger.
    @Test func aHeldBubbleStaysVisibleWhenTheStripMovesOn() {
        var physics = BubblePhysics()
        physics.arrange(["a", "b"], on: spots, entry: entry, inOrder: true)
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        physics.hold("b")
        let gone = (spot: CGPoint(x: 500, y: 200), size: CGFloat(1), fade: 0.0)
        physics.follow(["a": gone, "b": gone])
        for _ in 0..<120 { _ = physics.step(1.0 / 60) }
        #expect((physics.body("b")?.opacity ?? 0) > 0.99)
        #expect((physics.body("a")?.opacity ?? 1) < 0.1)
    }

    /// Four spots on a phone's board, and four bubbles big enough to press together there.
    private static let crowdedSpots = [
        CGPoint(x: 201, y: 239), CGPoint(x: 100.5, y: 86), CGPoint(x: 305.5, y: 91), CGPoint(x: 201, y: 401.5),
    ]
    private static let crowdedRadii: [(String, CGFloat)] = [("a", 79), ("b", 65), ("c", 93), ("d", 107)]

    private func crowded(inPlace: Bool) -> BubblePhysics {
        var physics = BubblePhysics()
        physics.arrange(
            Self.crowdedRadii.map(\.0), on: Self.crowdedSpots, entry: CGPoint(x: 482, y: 239), floor: 415, width: 402,
            inPlace: inPlace)
        for (id, radius) in Self.crowdedRadii { physics.setRadius(radius, for: id) }
        return physics
    }

    /// The furthest any bubble goes in one frame over `seconds`, at the rate the board asks for.
    private func furthestInAFrame(_ physics: inout BubblePhysics, seconds: Double) -> CGFloat {
        var furthest: CGFloat = 0
        var time = 0.0
        var frame = 1.0 / 120
        while time < seconds {
            let before = physics.bodies.map(\.position)
            let pace = physics.step(frame)
            for (from, body) in zip(before, physics.bodies) {
                furthest = max(furthest, hypot(body.position.x - from.x, body.position.y - from.y))
            }
            time += frame
            frame = pace == .full ? 1.0 / 120 : 1.0 / 30
        }
        return furthest
    }

    /// Breaks if bubbles resting pressed together are kicked each time the frame rate changes (Tim, 2026-12-22).
    @Test func aCrowdedBoardRestsWithoutKicks() {
        var physics = crowded(inPlace: false)
        _ = furthestInAFrame(&physics, seconds: 8)
        #expect(furthestInAFrame(&physics, seconds: 10) < 1)
    }

    /// Breaks if another day's bubbles slide in on their spots and drop to where they rest a moment later.
    @Test func anotherDaysBubblesArriveWhereTheyRest() {
        var physics = crowded(inPlace: true)
        physics.settle()
        #expect(physics.bodies.allSatisfy { $0.opacity == 1 })
        #expect(furthestInAFrame(&physics, seconds: 3) < 1)
    }

    /// Breaks if a bubble's badge can end up under the bubble above it, washed out (Tim, 2026-12-22).
    @Test func theLowerOfTwoBubblesIsInFront() {
        var physics = crowded(inPlace: true)
        physics.settle()
        let topDown = physics.bodies.sorted { $0.spot.y < $1.spot.y }
        for (upper, lower) in zip(topDown, topDown.dropFirst()) where upper.spot.y < lower.spot.y {
            #expect(upper.depth < lower.depth)
        }
    }

    /// Breaks if bubbles show before every one is measured, when none can be put where it rests.
    @Test func anotherDaysBubblesStayHiddenUntilMeasured() {
        var physics = BubblePhysics()
        physics.arrange(
            ["a", "b"], on: Self.crowdedSpots, entry: CGPoint(x: 482, y: 239), floor: 415, width: 402, inPlace: true)
        physics.setRadius(79, for: "a")
        physics.settle()
        _ = physics.step(1.0 / 120)
        #expect(physics.bodies.allSatisfy { $0.opacity == 0 })
    }

    /// Breaks if bubbles that glided home over each other after a hold are pushed apart in one frame.
    @Test func bubblesThatOverlapAfterAHoldEaseApart() {
        var physics = crowded(inPlace: false)
        _ = furthestInAFrame(&physics, seconds: 5)
        physics.hold("a", radius: 60)
        physics.heldPoint = CGPoint(x: 300, y: 560)
        for _ in 0..<60 { _ = physics.step(1.0 / 120) }
        physics.hold(nil)
        _ = furthestInAFrame(&physics, seconds: 0.75)
        #expect(furthestInAFrame(&physics, seconds: 3) < 3)
    }

    /// Breaks if a bubble let go on the strip is blocked by its neighbours on the way home: it hung below them for two
    /// seconds, then slipped past (2026-12-23).
    @Test func aBubbleLetGoOnTheStripGoesStraightHome() throws {
        let strip = BubbleStrip(zone: CGSize(width: 402, height: 415))
        let ids = ["a", "b", "c", "d", "e", "f"]
        var physics = BubblePhysics()
        var laidOut = strip
        laidOut.set(ids, glideToStart: false)
        physics.arrange(
            ids, on: ids.indices.map { laidOut.target($0).spot }, entry: entry, floor: 415, inOrder: true)
        physics.follow(Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, laidOut.target($0)) }))
        for id in ids { physics.setRadius(90, for: id) }
        _ = furthestInAFrame(&physics, seconds: 6)
        let before = try #require(physics.body("a")?.position)
        physics.hold("a", radius: 75)
        physics.heldPoint = CGPoint(x: 230, y: 380)
        for _ in 0..<120 { _ = physics.step(1.0 / 120) }
        physics.hold(nil)
        _ = physics.step(1.0 / 120)
        // In front of the ones it passes until it's nearly home.
        #expect(physics.landing == "a")
        for _ in 0..<120 { _ = physics.step(1.0 / 120) }
        #expect(physics.landing == nil)
        let after = try #require(physics.body("a")?.position)
        // Within its float.
        #expect(hypot(after.x - before.x, after.y - before.y) < 10)
    }
}
