import CoreGraphics
import Testing

@testable import Nudge

/// Today's bubbles move with soft physics (spec F3): they drift toward their place, push each other gently apart, and
/// when one leaves, the most important takes the first spot and each of the rest the nearest open one.
struct BubblePhysicsTests {
    /// Today's five spots, most prominent first (TodayView's).
    private let spots = [
        CGPoint(x: 100, y: 100), CGPoint(x: 258, y: 300), CGPoint(x: 88, y: 330), CGPoint(x: 300, y: 104),
        CGPoint(x: 378, y: 440),
    ]
    private let entry = CGPoint(x: 482, y: 239)

    private func positions(_ physics: BubblePhysics) -> [String: CGPoint] {
        Dictionary(uniqueKeysWithValues: physics.bodies.map { ($0.id, $0.position) })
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
}
