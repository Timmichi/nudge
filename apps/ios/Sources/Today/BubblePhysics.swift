import CoreGraphics
import Foundation
import NudgeUI

/// Soft physics for Today's bubbles (spec F3), ported from the motion prototype's Sim: each bubble springs toward its
/// spot and floats a little there, overlapping bubbles push each other gently apart, and a new bubble grows in at its
/// spot. While one is held (spec F6) it stays under the finger and is solid, and the rest shrink and rise out of the
/// way. Plain numbers in the board's points (402 × 478), with no SwiftUI, so a test can step it; `BubbleMotion` runs
/// it once a frame. The numbers are `NudgeMotion.Bubbles`'s and `NudgeMotion.Hold`'s.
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
    typealias H = NudgeMotion.Hold

    /// Most important first.
    private(set) var bodies: [Body] = []
    /// Reduce Motion: every bubble sits still on its spot, no spring, float or push.
    var still = false
    /// The lowest a bubble's bottom edge may come, in the board's points: just above the reminders tray (spec F3). A
    /// spot too low for its bubble's size is raised, and a push never sends one below it. The held one is the finger's.
    private(set) var floor: CGFloat = .infinity
    /// The "N more" chip, in the board's points: like the floor, nothing above it comes down onto it.
    var keepOut: CGRect?
    /// The bubbles with a face-and-name tag beside them (concept, look-5): the tag keeps neighbours off and stays
    /// above the floor too.
    private var tagged: Set<String> = []
    /// Let go low on the board: it springs back up to its spot rather than being lifted to the floor in one frame.
    private var returning: Set<String> = []
    private var clock: Double = 0
    /// Each bubble's measured radius, kept apart from the bodies: a bubble can be measured before it's arranged.
    private var radii: [String: CGFloat] = [:]
    /// The bubble being held, if any: it stays where the finger has it, and pushes the others without being pushed.
    private(set) var held: String?
    /// Where the finger has the held bubble, in the board's points.
    var heldPoint: CGPoint?
    /// Over an action, the held bubble shrinks behind the pill and pushes less.
    var overAction = false

    /// Where the bubbles that left at the last arrange were, so a moment can play where one was.
    private(set) var departed: [String: CGPoint] = [:]

    func body(_ id: String) -> Body? { bodies.first { $0.id == id } }

    /// Where a bubble is, or was when it last left.
    func position(of id: String) -> CGPoint? { body(id)?.position ?? departed[id] }

    /// Places the bubbles on the spots, both most important first. The most important takes the first spot; each of
    /// the rest takes the open spot nearest to where it is now, for the least movement in all (a new one counts as
    /// coming from `entry`). New bubbles grow in at their spot; the ones not in `ids` are gone.
    mutating func arrange(
        _ ids: [String], on spots: [CGPoint], entry: CGPoint, floor: CGFloat = .infinity, tagged: Set<String> = []
    ) {
        self.floor = floor
        self.tagged = tagged
        let ids = Array(ids.prefix(spots.count))
        departed = Dictionary(
            bodies.filter { !ids.contains($0.id) }.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
        radii = radii.filter { ids.contains($0.key) }
        if let held, !ids.contains(held) { hold(nil) }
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

    /// Picks a bubble up, or with nil lets go: it springs back to its spot from wherever it was let go.
    mutating func hold(_ id: String?) {
        if let held, id == nil { returning.insert(held) }
        held = id.flatMap { id in bodies.contains { $0.id == id } ? id : nil }
        heldPoint = held.flatMap { body($0)?.position }
        overAction = false
    }

    mutating func setRadius(_ radius: CGFloat, for id: String) {
        radii[id] = radius
        if let i = bodies.firstIndex(where: { $0.id == id }) { bodies[i].radius = radius }
    }

    /// Moves everything on by `dt` seconds. Returns how fast the board needs frames now.
    mutating func step(_ dt: Double) -> Pace {
        // An empty board (all done) needs no frames until a bubble comes.
        guard !bodies.isEmpty else { return .none }
        // While one is held the rest shrink and rise, leaving the lower board for the friend and the actions.
        let staged = held != nil
        let rise = staged ? H.stagedRise : 1
        let size = staged ? H.stagedScale : 1
        if still {
            // Each where it belongs at once; only the held one moves, with the finger.
            for i in bodies.indices {
                let isHeld = bodies[i].id == held
                bodies[i].position =
                    isHeld
                    ? heldPoint ?? bodies[i].position
                    : CGPoint(x: bodies[i].spot.x, y: min(bodies[i].spot.y * rise, floor - bodies[i].radius * size))
                bodies[i].scale = isHeld ? 1 : size
                bodies[i].opacity = 1
            }
            // A spot raised off the floor can land on a neighbour: pushed apart once, fully, then still.
            separate(passes: 40)
            for i in bodies.indices { bodies[i].velocity = .zero }
            return staged ? .full : .none
        }
        clock += dt
        let t = CGFloat(dt)
        let ease = CGFloat(1 - exp(-F.growRate * dt))
        // Springs toward each spot, bobbing gently there; the held one stays under the finger.
        for i in bodies.indices {
            var b = bodies[i]
            if b.id == held {
                b.position = heldPoint ?? b.position
                b.velocity = .zero
            } else {
                // Raised if its bubble is too big to rest there and bob without reaching the floor.
                let spot = CGPoint(x: b.spot.x, y: min(b.spot.y * rise, floor - b.radius - F.floatHeight))
                let bob = CGFloat(sin(clock * F.floatSpeed + Double(b.spot.x) * F.floatOffset)) * F.floatHeight
                b.velocity.dx += (F.stiffness * (spot.x - b.position.x) - F.damping * b.velocity.dx) * t
                b.velocity.dy += (F.stiffness * (spot.y + bob - b.position.y) - F.damping * b.velocity.dy) * t
                b.position.x += b.velocity.dx * t
                b.position.y += b.velocity.dy * t
            }
            b.scale += ((b.id == held ? 1 : size) - b.scale) * ease
            b.opacity += (1 - b.opacity) * Double(ease)
            bodies[i] = b
        }
        separate()
        let busy =
            staged
            || bodies.contains { hypot($0.velocity.dx, $0.velocity.dy) > F.busySpeed || abs($0.scale - size) > 0.01 }
        return busy ? .full : .float
    }

    /// Soft collisions, then the board's edges, a few times over, so a bubble held off the floor or the top hands the
    /// push to its neighbour.
    private mutating func separate(passes: Int = F.pushPasses) {
        // Soft collisions: two that overlap each move half of the way out; one pushed off the held bubble moves all
        // of the way, since the held one doesn't move.
        for _ in 0..<passes {
            for i in bodies.indices {
                for j in bodies.indices where j > i {
                    let a = bodies[i]
                    let b = bodies[j]
                    // One not yet measured pushes nothing and is pushed by nothing.
                    guard a.radius > 0, b.radius > 0, a.opacity > 0.05, b.opacity > 0.05 else { continue }
                    push(i, a.position, reach(a), j, b.position, reach(b))
                    // A tag keeps the other bubble's circle off it.
                    if let tag = tag(bodies[i]) { push(i, tag.centre, tag.reach, j, bodies[j].position, reach(b)) }
                    if let tag = tag(bodies[j]) { push(i, bodies[i].position, reach(a), j, tag.centre, tag.reach) }
                }
            }
            for i in bodies.indices { keepInside(i) }
        }
    }

    /// Pushes bodies `i` and `j` apart where circles round `p` (on i) and `q` (on j) overlap: each moves half of the way
    /// out; one pushed off the held bubble moves all of the way, since the held one doesn't move.
    private mutating func push(_ i: Int, _ p: CGPoint, _ rp: CGFloat, _ j: Int, _ q: CGPoint, _ rq: CGFloat) {
        let a = bodies[i]
        let b = bodies[j]
        let dx = q.x - p.x
        let dy = q.y - p.y
        let distance = max(hypot(dx, dy), 0.5)
        let overlap = (rp + rq) * F.pushTo - distance
        guard overlap > 0 else { return }
        let push = overlap / 4 / distance
        let moveA: CGFloat = a.id == held ? 0 : (b.id == held ? 2 : 1)
        let moveB: CGFloat = b.id == held ? 0 : (a.id == held ? 2 : 1)
        bodies[i].position.x -= dx * push * moveA
        bodies[i].position.y -= dy * push * moveA
        bodies[j].position.x += dx * push * moveB
        bodies[j].position.y += dy * push * moveB
        // Each loses its speed into the other, so two that rest pressed together don't keep a speed the push undoes
        // every frame (it would hold the board at full frame rate).
        let nx = dx / distance
        let ny = dy / distance
        let intoB = max(0, a.velocity.dx * nx + a.velocity.dy * ny)
        let intoA = min(0, b.velocity.dx * nx + b.velocity.dy * ny)
        bodies[i].velocity.dx -= nx * intoB
        bodies[i].velocity.dy -= ny * intoB
        bodies[j].velocity.dx -= nx * intoA
        bodies[j].velocity.dy -= ny * intoA
    }

    /// A tagged bubble's tag, in the board's points, at the bubble's size now.
    private func tag(_ body: Body) -> (centre: CGPoint, reach: CGFloat, bottom: CGFloat)? {
        guard tagged.contains(body.id), body.radius > 0 else { return nil }
        let k = reach(body) / body.radius
        let tag = BubbleView.tag(radius: body.radius)
        return (
            CGPoint(x: body.position.x + tag.centre.dx * k, y: body.position.y + tag.centre.dy * k), tag.reach * k,
            tag.bottom * k
        )
    }

    /// Keeps a bubble on the board: its bottom never below the floor (the reminders tray, spec F3), and its top never
    /// above the board's top, where it would be cut off under the day strip, except while one is held (the rest rise
    /// out of the way on purpose). The held one is the finger's, and one just let go springs back from wherever it was.
    private mutating func keepInside(_ i: Int) {
        let b = bodies[i]
        guard b.id != held else { return }
        let lowest = floor - max(reach(b), tag(b)?.bottom ?? 0)
        if returning.contains(b.id) {
            // Back between the floor and the top before the bounds hold it again, so it springs home from either.
            guard b.position.y <= lowest, held != nil || b.position.y >= reach(b) else { return }
            returning.remove(b.id)
        }
        if b.position.y > lowest {
            bodies[i].position.y = lowest
            bodies[i].velocity.dy = min(b.velocity.dy, 0)
        } else if held == nil, b.position.y < reach(b), lowest >= reach(b) {
            bodies[i].position.y = reach(b)
            bodies[i].velocity.dy = max(b.velocity.dy, 0)
        }
        if let chip = keepOut {
            // From the bubble's left edge to its tag's right end, and down to whichever reaches lower.
            let tag = tag(bodies[i])
            let x = bodies[i].position.x
            let left = x - reach(b)
            let right = max(x + reach(b), tag.map { $0.centre.x + $0.reach } ?? 0)
            let above = chip.minY - 4 - max(reach(b), tag?.bottom ?? 0)
            if right > chip.minX, left < chip.maxX, bodies[i].position.y > above {
                bodies[i].position.y = above
                bodies[i].velocity.dy = min(bodies[i].velocity.dy, 0)
            }
        }
    }

    /// How far a bubble pushes the others: its radius at its size now, the held one lifted (and smaller over an
    /// action).
    private func reach(_ body: Body) -> CGFloat {
        guard body.id == held else { return body.radius * body.scale }
        return body.radius * H.liftScale * (overAction ? H.overActionRadius : 1)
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
