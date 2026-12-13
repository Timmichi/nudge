import CoreGraphics
import Foundation
import NudgeUI

/// Soft physics for Today's bubbles (spec F3), ported from the motion prototype's Sim: each bubble springs toward its
/// spot and floats a little there, overlapping bubbles push each other gently apart, and a new bubble grows in at its
/// spot. Plain numbers in the board's points (402 × 478), with no SwiftUI, so a test can step it; `BubbleMotion` runs
/// it once a frame. The numbers are `NudgeMotion.Bubbles`'s.
struct BubblePhysics {
    struct Body: Equatable {
        let id: String
        /// Where it rests.
        var spot: CGPoint
        /// Half its width as laid out (0 until measured, and then it pushes nothing).
        var radius: CGFloat = 0
        var position: CGPoint
        var velocity: CGVector = .zero
        var scale: CGFloat
        var opacity: Double
    }

    typealias F = NudgeMotion.Bubbles

    /// Most important first.
    private(set) var bodies: [Body] = []
    /// Reduce Motion: every bubble sits still on its spot, no spring, float or push.
    var still = false
    private var clock: Double = 0
    /// Each bubble's measured radius, kept apart from the bodies: a bubble can be measured before it's arranged.
    private var radii: [String: CGFloat] = [:]

    func body(_ id: String) -> Body? { bodies.first { $0.id == id } }

    /// Places the bubbles on the spots, both most important first. The most important takes the first spot; each of
    /// the rest takes the open spot nearest to where it is now, for the least movement in all (a new one counts as
    /// coming from `entry`). New bubbles grow in at their spot; the ones not in `ids` are gone.
    mutating func arrange(_ ids: [String], on spots: [CGPoint], entry: CGPoint) {
        let ids = Array(ids.prefix(spots.count))
        radii = radii.filter { ids.contains($0.key) }
        guard !ids.isEmpty else {
            bodies = []
            return
        }
        let current = Dictionary(bodies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let others = ids.dropFirst().map { current[$0]?.position ?? entry }
        let open = Array(1..<ids.count)
        // Ties (all new, so every order costs the same) keep importance order: the first order found, unless another
        // is clearly cheaper rather than lower by rounding.
        var best = open
        var bestCost = Self.cost(others, open, spots)
        for order in Self.orders(open) {
            let cost = Self.cost(others, order, spots)
            if cost < bestCost - 0.5 {
                best = order
                bestCost = cost
            }
        }
        bodies = zip(ids, [0] + best).map { id, slot in
            var body =
                current[id]
                ?? Body(
                    id: id, spot: spots[slot], position: spots[slot], scale: still ? 1 : F.growFrom,
                    opacity: still ? 1 : 0)
            body.spot = spots[slot]
            body.radius = radii[id] ?? 0
            return body
        }
    }

    mutating func setRadius(_ radius: CGFloat, for id: String) {
        radii[id] = radius
        if let i = bodies.firstIndex(where: { $0.id == id }) { bodies[i].radius = radius }
    }

    /// Moves everything on by `dt` seconds. Returns how fast the board needs frames now.
    mutating func step(_ dt: Double) -> Pace {
        // An empty board (all done) needs no frames until a bubble comes.
        guard !bodies.isEmpty else { return .none }
        if still {
            for i in bodies.indices {
                bodies[i].position = bodies[i].spot
                bodies[i].velocity = .zero
                bodies[i].scale = 1
                bodies[i].opacity = 1
            }
            return .none
        }
        clock += dt
        let t = CGFloat(dt)
        let ease = CGFloat(1 - exp(-F.growRate * dt))
        // Springs toward each spot, bobbing gently there.
        for i in bodies.indices {
            let spot = bodies[i].spot
            let bob = CGFloat(sin(clock * F.floatSpeed + Double(spot.x) * F.floatOffset)) * F.floatHeight
            var b = bodies[i]
            b.velocity.dx += (F.stiffness * (spot.x - b.position.x) - F.damping * b.velocity.dx) * t
            b.velocity.dy += (F.stiffness * (spot.y + bob - b.position.y) - F.damping * b.velocity.dy) * t
            b.position.x += b.velocity.dx * t
            b.position.y += b.velocity.dy * t
            b.scale += (1 - b.scale) * ease
            b.opacity += (1 - b.opacity) * Double(ease)
            bodies[i] = b
        }
        // Soft collisions: two that overlap each move half of the way out.
        for _ in 0..<F.pushPasses {
            for i in bodies.indices {
                for j in bodies.indices where j > i {
                    let a = bodies[i]
                    let b = bodies[j]
                    // One not yet measured pushes nothing and is pushed by nothing.
                    guard a.radius > 0, b.radius > 0, a.opacity > 0.05, b.opacity > 0.05 else { continue }
                    let dx = b.position.x - a.position.x
                    let dy = b.position.y - a.position.y
                    let distance = max(hypot(dx, dy), 0.5)
                    let overlap = (a.radius * a.scale + b.radius * b.scale) * F.pushTo - distance
                    guard overlap > 0 else { continue }
                    let push = overlap / 4 / distance
                    bodies[i].position.x -= dx * push
                    bodies[i].position.y -= dy * push
                    bodies[j].position.x += dx * push
                    bodies[j].position.y += dy * push
                    // Each loses its speed into the other, so two that rest pressed together don't keep a speed
                    // the push undoes every frame (it would hold the board at full frame rate).
                    let nx = dx / distance
                    let ny = dy / distance
                    let intoB = max(0, a.velocity.dx * nx + a.velocity.dy * ny)
                    let intoA = min(0, b.velocity.dx * nx + b.velocity.dy * ny)
                    bodies[i].velocity.dx -= nx * intoB
                    bodies[i].velocity.dy -= ny * intoB
                    bodies[j].velocity.dx -= nx * intoA
                    bodies[j].velocity.dy -= ny * intoA
                }
            }
        }
        let busy = bodies.contains { hypot($0.velocity.dx, $0.velocity.dy) > F.busySpeed || $0.scale < 0.99 }
        return busy ? .full : .float
    }

    enum Pace {
        /// Moving: full frame rate.
        case full
        /// Only floating: 30 fps is plenty.
        case float
        /// Nothing moves (Reduce Motion, or no bubbles): no frames.
        case none
    }

    /// The sum of squared distances from each bubble to the spot it would take.
    private static func cost(_ from: [CGPoint], _ slots: [Int], _ spots: [CGPoint]) -> CGFloat {
        zip(from, slots).reduce(0) { sum, pair in
            let spot = spots[pair.1]
            return sum + pow(pair.0.x - spot.x, 2) + pow(pair.0.y - spot.y, 2)
        }
    }

    /// Every order of `items` (at most 4 on Today, so 24).
    private static func orders(_ items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { i in
            var rest = items
            let first = rest.remove(at: i)
            return orders(rest).map { [first] + $0 }
        }
    }
}
