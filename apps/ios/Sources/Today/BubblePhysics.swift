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
        /// On a strip: how big it should be (a share of its own size) and how visible.
        var size: CGFloat = 1
        var fade: Double = 1
        /// How near the front it's drawn: the lower of two is in front, so its badge, at its top right, isn't washed out
        /// under the bubble above. By where it rests, so it doesn't change as they float.
        var depth: Double { Double(spot.y) }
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
    /// The board's width for a cluster, in the board's points: no bubble's edge goes past either side,
    /// where the screen would cut it off (Tim, 2026-12-14). Unbounded on a strip, whose next bubble peeks
    /// in off the right edge on purpose.
    private(set) var width: CGFloat = .infinity
    /// Each cluster bubble's place in the arrangement, before the whole cluster is moved to the middle (`gather`).
    private var places: [String: CGPoint] = [:]
    /// Springing home after a hold ends (the one let go, and any it pushed off the board) rather than jumping to the
    /// floor or the top in one frame, with how long each has left before the bounds hold it anyway.
    private(set) var returning: [String: Double] = [:]
    /// Where each bubble was just before one was lifted, without its bob: let go with nothing answered, every bubble
    /// glides back there, passing through the others, and pushes again once it's home. Without this, bubbles pressed
    /// together blocked each other on the way home and stayed in new places, shaking (Tim, 2026-12-15).
    private(set) var homes: [String: CGPoint] = [:]
    /// How long the bubbles still going home have before they push again anyway.
    private var homingLeft: Double = 0
    /// How hard bubbles that touch push each other, up to 1, rising over `pushBack`: none below 0, while they glide home
    /// or to new spots, so two that ended up overlapping ease apart instead of jumping apart in one frame.
    private var pushing: Double = 1
    /// Another day's bubbles, placed but not moving yet: unseen until all are measured, then settled before they're
    /// first drawn (`settle`).
    private var arriving = false
    /// Whether `settle` has run since they were last placed or measured.
    private var settled = false
    private var clock: Double = 0
    /// Each bubble's measured radius, kept apart from the bodies: a bubble can be measured before it's arranged, and one
    /// that leaves and comes straight back (its save failed) isn't measured again.
    private(set) var radii: [String: CGFloat] = [:]
    /// The bubble being held, if any: it stays where the finger has it, and pushes the others without being pushed.
    private(set) var held: String?
    /// The bubble just let go, until it's nearly home and past the others' words: drawn over the ones it passes, which
    /// stay faint until then (`isFaint`).
    private(set) var landing: String?
    /// The held bubble's radius in the board's points when it's drawn at one size whatever its words
    /// (`NudgeMotion.Hold.heldSize`), so it pushes the others off as far as it's drawn; its own radius when nil.
    private(set) var heldRadius: CGFloat?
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
    /// With `inOrder` (a strip), each bubble takes the spot at its own place instead. With `inPlace`
    /// (another day sliding in) new bubbles appear already in place instead of growing in, once `settle` has every one
    /// where it rests. A cluster (a `floor` and a `width`) settles in the middle of them (`gather`).
    mutating func arrange(
        _ ids: [String], on spots: [CGPoint], entry: CGPoint, floor: CGFloat = .infinity, width: CGFloat = .infinity,
        inOrder: Bool = false, inPlace: Bool = false
    ) {
        self.floor = floor
        self.width = width
        settled = false
        let ids = Array(ids.prefix(spots.count))
        departed = Dictionary(
            bodies.filter { !ids.contains($0.id) }.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
        if let held, !ids.contains(held) { hold(nil) }
        // Only bubbles still on the board spring back: one answered just after it was let go takes its timer with it.
        returning = returning.filter { ids.contains($0.key) }
        guard !ids.isEmpty else {
            bodies = []
            places = [:]
            arriving = false
            return
        }
        if inPlace { arriving = !still }
        let current = Dictionary(bodies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Where each was before a lift, if one was held: the rest had risen and been pushed out of the way, which says
        // nothing about where they belong. Measured in the arrangement, before the cluster was moved to the middle.
        let others = ids.dropFirst().map { id in
            guard let now = current[id] else { return entry }
            let at = homes[id] ?? now.position
            guard let place = places[id] else { return at }
            return CGPoint(x: at.x - now.spot.x + place.x, y: at.y - now.spot.y + place.y)
        }
        let open = Array(1..<ids.count)
        // One left beside the first stays on its side: the pair is centred either way, so it needn't cross over.
        let eitherSide = gathers && ids.count == 2 && spots.count > 2 && current[ids[1]] != nil
        // Ties (all new, so every order costs the same) keep importance order: the first order found, unless another
        // is clearly cheaper rather than lower by rounding.
        var best = open
        var bestCost = Self.cost(others, open, spots)
        for order in inOrder ? [] : eitherSide ? [[1], [2]] : Self.orders(open) {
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
                    id: id, spot: spots[slot], position: spots[slot], scale: still || inPlace ? 1 : F.growFrom,
                    opacity: still ? 1 : 0)
            body.spot = spots[slot]
            body.radius = radii[id] ?? 0
            // About to show for the first time as the cluster turns out not to fit: it starts on the strip.
            if inOrder, body.opacity < 0.05, body.fade == 1, id != held { body.position = spots[slot] }
            if !inOrder {
                body.size = 1
                body.fade = 1
            }
            return body
        }
        places = [:]
        if gathers {
            places = Dictionary(bodies.map { ($0.id, $0.spot) }, uniquingKeysWith: { a, _ in a })
            // Until a new one is measured, the rest stay where they rest now rather than setting off twice.
            for i in bodies.indices { bodies[i].spot = current[bodies[i].id]?.spot ?? bodies[i].spot }
            gather()
        }
        // Still going home only if its spot is the same: one given a new spot goes there instead.
        homes = homes.filter { id, _ in bodies.contains { $0.id == id && $0.spot == current[id]?.spot } }
        springOntoBoard()
    }

    /// The edges are new, or a bubble's size is: one past a cluster's side (the strip's peeking bubble, as five became
    /// four), above its top or below the floor (the strip's and the hint's are higher) springs onto the board instead of
    /// jumping there in one frame.
    private mutating func springOntoBoard() {
        for b in bodies
        where b.position.y > floor - reach(b)
            || (width.isFinite
                && (b.position.x < reach(b) || b.position.x > width - reach(b)
                    || held == nil && b.position.y < reach(b)))
        {
            returning[b.id] = H.springBack
        }
    }

    /// Every bubble, where it is and where it rests, `dx` points to the right: the board's points start elsewhere now.
    mutating func shift(by dx: CGFloat) {
        for i in bodies.indices {
            bodies[i].position.x += dx
            bodies[i].spot.x += dx
        }
        for id in homes.keys { homes[id]?.x += dx }
        heldPoint?.x += dx
    }

    /// The strip has moved: each bubble's spot, size and visibility now, by its id. `dx` is how far the strip carried
    /// them with it since last time: they go along at once, and fade as they cross its ends. Left to spring after it,
    /// they trailed the finger by a quarter of a second and faded out while still in view (Tim, 2026-12-28).
    mutating func follow(_ targets: [String: (spot: CGPoint, size: CGFloat, fade: Double)], carriedBy dx: CGFloat = 0) {
        for i in bodies.indices {
            guard let target = targets[bodies[i].id] else { continue }
            // One going home after a hold goes along with the strip.
            homes[bodies[i].id]?.x += target.spot.x - bodies[i].spot.x
            homes[bodies[i].id]?.y += target.spot.y - bodies[i].spot.y
            if dx != 0, bodies[i].id != held {
                bodies[i].position.x += dx
                // The one just let go is still where the finger left it: it fades as it goes home.
                if bodies[i].id != landing {
                    bodies[i].opacity = min(max(bodies[i].opacity + target.fade - bodies[i].fade, 0), 1)
                }
            }
            bodies[i].spot = target.spot
            bodies[i].size = target.size
            // The held bubble stays fully visible under the finger, even if the strip moves it off an end meanwhile.
            bodies[i].fade = bodies[i].id == held ? 1 : target.fade
        }
    }

    /// Picks a bubble up, or with nil lets go: it springs back to its spot from wherever it was let go.
    mutating func hold(_ id: String?, radius: CGFloat? = nil) {
        let letGo = held
        if held != nil, id == nil {
            for b in bodies where b.id == held || b.position.y < reach(b) || b.position.y > floor - reach(b) {
                returning[b.id] = H.springBack
            }
        }
        held = id.flatMap { id in bodies.contains { $0.id == id } ? id : nil }
        // Picked up: where every bubble is now (a strip's move with the strip, `follow`). Only the settled ones: one
        // still gliding to a new spot, or springing back onto the board, carries on there. Picked up again before
        // they're all home, the first places stand.
        if held != nil, homes.isEmpty, !still {
            homes = Dictionary(
                bodies.filter { hypot($0.velocity.dx, $0.velocity.dy) <= F.busySpeed && returning[$0.id] == nil }
                    .map { ($0.id, unbobbed($0)) },
                uniquingKeysWith: { a, _ in a })
        }
        if held == nil, !homes.isEmpty { homingLeft = H.homeBy }
        landing = held == nil ? letGo : nil
        heldRadius = held == nil ? nil : radius
        heldPoint = held.flatMap { body($0)?.position }
        overAction = false
    }

    mutating func setRadius(_ radius: CGFloat, for id: String) {
        radii[id] = radius
        settled = false
        guard let i = bodies.firstIndex(where: { $0.id == id }), bodies[i].radius != radius else { return }
        bodies[i].radius = radius
        let before = bodies.map(\.spot)
        gather()
        for (body, spot) in zip(bodies, before) where body.spot != spot { homes[body.id] = nil }
        springOntoBoard()
    }

    /// A cluster, with room to gather in.
    private var gathers: Bool { width.isFinite && floor.isFinite }

    /// Rests the cluster in the middle of its room (Tim, 2026-12-23: "it should always gravitate towards the middle"):
    /// where the bubbles settle from their places, by their real sizes, with the whole group then moved so the space
    /// left and right of it, and above and below, is even. Does nothing until every bubble is measured. One not seen yet
    /// starts there, so it never shows in one place and then moves to another.
    private mutating func gather() {
        guard gathers, bodies.allSatisfy({ $0.radius > 0 }) else { return }
        var trial = self
        trial.still = true
        trial.held = nil
        trial.returning = [:]
        for i in trial.bodies.indices { trial.bodies[i].spot = places[bodies[i].id] ?? bodies[i].spot }
        _ = trial.advance(0)
        trial.separate(passes: 400)
        let group = trial.bodies.map {
            CGRect(origin: $0.position, size: .zero).insetBy(dx: -$0.radius, dy: -$0.radius)
        }.reduce(CGRect.null) { $0.union($1) }
        for i in bodies.indices {
            let at = trial.bodies[i].position
            let spot = CGPoint(x: at.x + width / 2 - group.midX, y: at.y + floor / 2 - group.midY)
            if bodies[i].opacity < 0.05, bodies[i].id != held {
                bodies[i].position = spot
            } else if bodies[i].spot != spot {
                // They pass through each other on their way, or two that swap sides would block each other and stay
                // stuck, and push again once they're nearly there.
                pushing = -1
            }
            bodies[i].spot = spot
        }
    }

    /// Whether `ids` rest side by side as a cluster, or some end up pressed over each other because there's no room; nil
    /// until every one is measured.
    func fits(_ ids: [String], on spots: [CGPoint], floor: CGFloat, width: CGFloat) -> Bool? {
        guard ids.allSatisfy({ radii[$0] ?? 0 > 0 }) else { return nil }
        var trial = BubblePhysics()
        trial.still = true
        trial.radii = radii
        // Each one's spot is then where it rests (`gather`).
        trial.arrange(ids, on: spots, entry: .zero, floor: floor, width: width)
        let bodies = trial.bodies
        return bodies.indices.allSatisfy { i in
            bodies[(i + 1)...].allSatisfy { other in
                hypot(bodies[i].spot.x - other.spot.x, bodies[i].spot.y - other.spot.y)
                    >= (bodies[i].radius + other.radius) * F.fitsAt
            }
        }
    }

    /// Runs another day's bubbles to rest at once, before they're first drawn, and shows them. Placed on their spots and
    /// left to push each other while on show, they slid in too high and dropped a moment later (Tim, 2026-12-22: "it
    /// shows up higher and then it goes lower"). Does nothing until every bubble is measured, nor once they've moved.
    mutating func settle() {
        guard arriving, !settled, bodies.allSatisfy({ $0.radius > 0 }) else { return }
        settled = true
        for i in bodies.indices { bodies[i].opacity = bodies[i].fade }
        returning = [:]
        for _ in 0..<Int(F.settleTime / F.stepTime) { _ = advance(F.stepTime) }
    }

    /// Moves everything on by `dt` seconds, in equal short steps whatever the screen's frame rate. Returns how fast the
    /// board needs frames now. In one long step the spring presses bubbles that touch further together before the push
    /// parts them, so each change between 30 and 120 fps moved where they rest and kicked them sideways (Tim,
    /// 2026-12-22: "the bubble on the bottom" glitched).
    mutating func step(_ dt: Double) -> Pace {
        if arriving {
            settle()
            guard bodies.allSatisfy({ $0.radius > 0 }) else { return .full }
            arriving = false
        }
        let count = still ? 1 : max(1, Int((dt / F.stepTime).rounded()))
        var pace = Pace.none
        for _ in 0..<count { pace = advance(dt / Double(count)) }
        return pace
    }

    private mutating func advance(_ dt: Double) -> Pace {
        // An empty board (all done) needs no frames until a bubble comes.
        guard !bodies.isEmpty else { return .none }
        // While one is held the rest shrink and rise, leaving the lower board for the friend and the actions.
        let staged = held != nil
        let rise = staged ? H.stagedRise : 1
        let size = staged ? H.stagedScale : 1
        if still {
            // Nothing glides home: every bubble is placed and pushed at once.
            homes = [:]
            landing = nil
            pushing = 1
            // Each where it belongs at once; only the held one moves, with the finger.
            for i in bodies.indices {
                let isHeld = bodies[i].id == held
                bodies[i].position =
                    isHeld
                    ? heldPoint ?? bodies[i].position
                    : rest(bodies[i], rise: rise, radius: bodies[i].radius * size, floats: false)
                bodies[i].scale = isHeld ? 1 : size * bodies[i].size
                bodies[i].opacity = bodies[i].fade
            }
            // A spot raised off the floor can land on a neighbour: pushed apart once, fully, then still.
            separate(passes: 40)
            for i in bodies.indices { bodies[i].velocity = .zero }
            return staged ? .full : .none
        }
        clock += dt
        returning = returning.mapValues { $0 - dt }
        let t = CGFloat(dt)
        let ease = CGFloat(1 - exp(-F.growRate * dt))
        let start = bodies.map(\.position)
        let pulls = floating(rise: rise)
        // Springs toward each spot, floating gently there; the held one stays under the finger.
        for i in bodies.indices {
            var b = bodies[i]
            if b.id == held {
                b.position = heldPoint ?? b.position
                b.velocity = .zero
            } else {
                b.velocity.dx += (F.stiffness * (pulls[i].x - b.position.x) - F.damping * b.velocity.dx) * t
                b.velocity.dy += (F.stiffness * (pulls[i].y - b.position.y) - F.damping * b.velocity.dy) * t
                b.position.x += b.velocity.dx * t
                b.position.y += b.velocity.dy * t
            }
            b.scale += ((b.id == held ? 1 : size * b.size) - b.scale) * ease
            b.opacity += (b.fade - b.opacity) * Double(ease)
            bodies[i] = b
        }
        if let id = landing {
            // Before the homes go, below: without them, one its neighbours keep off its spot counts as on its way.
            let onItsWay =
                body(id).map { b in
                    let end = headed(b)
                    return hypot(b.position.x - end.x, b.position.y - end.y) > b.radius / 2
                } ?? false
            // Once they all push at full strength again, that keeps their words apart.
            let apart = homes.isEmpty && pushing == 1
            if apart || !onItsWay && !bodies.contains(where: { isFaint($0.id) }) { landing = nil }
        }
        if !staged, !homes.isEmpty {
            homingLeft -= dt
            // All home together: each near where it was (it trails its float by up to 3 pt) and nearly still. One home
            // before the others keeps its place until they are, or it would drift toward its spot, the others no longer
            // pushing it. Out of time: every one pushes again.
            let allHome = homes.keys.allSatisfy { id in
                guard let b = body(id), let home = home(b) else { return true }
                let at = unbobbed(b)
                return hypot(at.x - home.x, at.y - home.y) <= 3
                    && hypot(b.velocity.dx, b.velocity.dy) <= F.busySpeed
            }
            if allHome || homingLeft <= 0 { homes = [:] }
        }
        // Picked up while they glide, they push from then on, but still gently at first.
        if staged { pushing = max(0, pushing) }
        pushing = staged || homes.isEmpty ? min(1, pushing + dt / H.pushBack) : 0
        separate()
        // One pressed against another or an edge keeps only the speed it really moved at. Otherwise the spring's pull
        // builds up unseen until it slips past in a jerk, and holds the board at full frame rate meanwhile.
        for i in bodies.indices where bodies[i].id != held {
            let moved = hypot(bodies[i].position.x - start[i].x, bodies[i].position.y - start[i].y) / t
            let speed = hypot(bodies[i].velocity.dx, bodies[i].velocity.dy)
            guard speed > moved else { continue }
            bodies[i].velocity.dx *= moved / speed
            bodies[i].velocity.dy *= moved / speed
        }
        let busy =
            staged
            || bodies.contains {
                hypot($0.velocity.dx, $0.velocity.dy) > F.busySpeed || abs($0.scale - size * $0.size) > 0.01
            }
        return busy ? .full : .float
    }

    /// Where a bubble rests: its spot, risen while one is held, but with all of it on the board, and room to float:
    /// clear of the floor and, unless one is held, of the top, and in a cluster of both sides.
    private func rest(_ b: Body, rise: CGFloat, radius: CGFloat, floats: Bool) -> CGPoint {
        let side = radius + (floats ? F.floatWidth : 0)
        let reach = radius + (floats ? F.floatHeight : 0)
        return inside(CGPoint(x: b.spot.x, y: b.spot.y * rise), side: side, reach: reach)
    }

    /// `point`, moved in so a bubble there is `reach` from the floor and, unless one is held, from the top, and in a
    /// cluster `side` from both sides.
    private func inside(_ point: CGPoint, side: CGFloat, reach: CGFloat) -> CGPoint {
        var x = point.x
        if width.isFinite, width >= 2 * side { x = min(max(x, side), width - side) }
        return CGPoint(x: x, y: min(held == nil ? max(point.y, reach) : point.y, floor - reach))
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
                    // One not yet measured pushes nothing and is pushed by nothing, nor does one going home after a hold
                    // or to a new spot.
                    guard pushing > 0, a.radius > 0, b.radius > 0, a.opacity > 0.05, b.opacity > 0.05 else { continue }
                    guard held != nil || (homes[a.id] == nil && homes[b.id] == nil) else { continue }
                    let dx = b.position.x - a.position.x
                    let dy = b.position.y - a.position.y
                    let distance = max(hypot(dx, dy), 0.5)
                    let overlap = (reach(a) + reach(b)) * F.pushTo - distance
                    guard overlap > 0 else { continue }
                    let strength = CGFloat(pushing * pushing)
                    let push = overlap / 4 / distance * strength
                    let moveA: CGFloat = a.id == held ? 0 : (b.id == held ? 2 : 1)
                    let moveB: CGFloat = b.id == held ? 0 : (a.id == held ? 2 : 1)
                    bodies[i].position.x -= dx * push * moveA
                    bodies[i].position.y -= dy * push * moveA
                    bodies[j].position.x += dx * push * moveB
                    bodies[j].position.y += dy * push * moveB
                    // Each loses its speed into the other, so two that rest pressed together don't keep a speed
                    // the push undoes every frame (it would hold the board at full frame rate).
                    let nx = dx / distance
                    let ny = dy / distance
                    let intoB = max(0, a.velocity.dx * nx + a.velocity.dy * ny) * strength
                    let intoA = min(0, b.velocity.dx * nx + b.velocity.dy * ny) * strength
                    bodies[i].velocity.dx -= nx * intoB
                    bodies[i].velocity.dy -= ny * intoB
                    bodies[j].velocity.dx -= nx * intoA
                    bodies[j].velocity.dy -= ny * intoA
                }
            }
            for i in bodies.indices { keepInside(i) }
        }
    }

    /// Keeps a bubble on the board: its bottom never below the floor (the reminders tray, spec F3), in a cluster its
    /// edges never past the sides, and its top never above the board's top, where it would be cut off under the day strip, except while one is held (the rest rise
    /// out of the way on purpose). The held one is the finger's, and one just let go springs back from wherever it was.
    private mutating func keepInside(_ i: Int) {
        let b = bodies[i]
        guard b.id != held else { return }
        let lowest = floor - reach(b)
        if let left = returning[b.id] {
            // Back between the floor and the top before the bounds hold it again, so it springs home from either; one
            // its neighbours keep out has `springBack` at most. With Reduce Motion nothing springs: it's back on its
            // spot at once, and the bounds hold it straight away.
            let back =
                b.position.y <= lowest && (held != nil || b.position.y >= reach(b))
                && (!width.isFinite || (b.position.x >= reach(b) && b.position.x <= width - reach(b)))
            if !still, !back, left > 0 { return }
            // Out of time and still past an edge: eased in over `boundsBack`, never put there in one frame.
            if !still, !back, left > -H.boundsBack {
                let pull = CGFloat(pow(-left / H.boundsBack, 2))
                var x = b.position.x
                if width.isFinite, width >= 2 * reach(b) { x = min(max(x, reach(b)), width - reach(b)) }
                var y = min(b.position.y, lowest)
                if held == nil, lowest >= reach(b) { y = max(y, reach(b)) }
                bodies[i].position.x += (x - b.position.x) * pull
                bodies[i].position.y += (y - b.position.y) * pull
                return
            }
            returning[b.id] = nil
        }
        if width.isFinite, width >= 2 * reach(b) {
            if b.position.x < reach(b) {
                bodies[i].position.x = reach(b)
                bodies[i].velocity.dx = max(b.velocity.dx, 0)
            } else if b.position.x > width - reach(b) {
                bodies[i].position.x = width - reach(b)
                bodies[i].velocity.dx = min(b.velocity.dx, 0)
            }
        }
        if b.position.y > lowest {
            bodies[i].position.y = lowest
            bodies[i].velocity.dy = min(b.velocity.dy, 0)
        } else if held == nil, b.position.y < reach(b), lowest >= reach(b) {
            bodies[i].position.y = reach(b)
            bodies[i].velocity.dy = max(b.velocity.dy, 0)
        }
    }

    /// Where a bubble is headed with none held: back where it was before the lift, or to its spot if that's new. Raised
    /// if it's too big to rest there and bob without reaching the floor; moved in off a side.
    private func headed(_ b: Body) -> CGPoint {
        home(b) ?? rest(b, rise: 1, radius: b.radius, floats: true)
    }

    /// Where a bubble going home after a hold is headed: where it was, kept on the board as it is now (the floor, the
    /// sides and its size can change on the way), like `rest`.
    private func home(_ b: Body) -> CGPoint? {
        guard let home = homes[b.id] else { return nil }
        return inside(home, side: b.radius + F.floatWidth, reach: b.radius + F.floatHeight)
    }

    /// Where the springs pull each bubble now: where it's headed, plus its float. Two whose floats would press them
    /// together are pulled a little apart instead. Left to push each other off, they stopped and started with every touch.
    private func floating(rise: CGFloat) -> [CGPoint] {
        var points = bodies.map { b in
            let spot = held == nil ? headed(b) : rest(b, rise: rise, radius: b.radius, floats: true)
            let bob = bob(b)
            return CGPoint(x: spot.x + bob.dx, y: spot.y + bob.dy)
        }
        guard held == nil, homes.isEmpty else { return points }
        // One off the strip's end, or not measured yet, is in nobody's way.
        let shown = bodies.indices.filter { bodies[$0].radius > 0 && bodies[$0].opacity > 0.05 }
        let reaches = bodies.map(reach)
        for _ in 0..<F.floatPasses {
            for i in shown {
                for j in shown where j > i {
                    let dx = points[j].x - points[i].x
                    let dy = points[j].y - points[i].y
                    let distance = max(hypot(dx, dy), 0.5)
                    let short = (reaches[i] + reaches[j]) * F.floatApart - distance
                    guard short > 0 else { continue }
                    let push = CGVector(dx: dx / distance * short / 2, dy: dy / distance * short / 2)
                    points[i] = CGPoint(x: points[i].x - push.dx, y: points[i].y - push.dy)
                    points[j] = CGPoint(x: points[j].x + push.dx, y: points[j].y + push.dy)
                }
            }
            for i in shown { points[i] = inside(points[i], side: reaches[i], reach: reaches[i]) }
        }
        return points
    }

    /// Its gentle float now, up and down and a little sideways, on the bubble's own timing.
    private func bob(_ b: Body) -> CGVector {
        let own = Double(BubbleStrip.share(b.id))
        let time = F.floatTime.lowerBound + (F.floatTime.upperBound - F.floatTime.lowerBound) * own
        let turns = (clock / time + own * 7) * 2 * .pi
        return CGVector(dx: sin(turns / F.floatSway) * F.floatWidth, dy: sin(turns) * F.floatHeight)
    }

    /// Where a bubble is, without its float.
    private func unbobbed(_ b: Body) -> CGPoint {
        let bob = bob(b)
        return CGPoint(x: b.position.x - bob.dx, y: b.position.y - bob.dy)
    }

    /// Whether a bubble is drawn faint: while another is held, and once that one is let go, while it has still to glide
    /// over this one's words. Bubbles are clear glass, so both bubbles' words would be read at once.
    func isFaint(_ id: String) -> Bool {
        if let held { return id != held }
        guard let landing, id != landing, let other = body(id), let mover = body(landing) else { return false }
        return passes(mover, over: other)
    }

    /// Whether `mover`'s way home, from where it is now, crosses another's words: where they are, or will be at home. Two
    /// that rest a little over each other's words (a row on a short board) aren't crossing just by being home, nor by
    /// floating up to 8 pt nearer.
    private func passes(_ mover: Body, over other: Body) -> Bool {
        let end = headed(mover)
        let start = mover.position
        let way = CGVector(dx: end.x - start.x, dy: end.y - start.y)
        let there = headed(other)
        let atRest = hypot(end.x - there.x, end.y - there.y)
        let words = min(mover.radius + other.radius - 2 * BubbleView.margin, atRest - 8)
        return [other.position, there].contains { point in
            let along = (point.x - start.x) * way.dx + (point.y - start.y) * way.dy
            let share = min(max(along / max(way.dx * way.dx + way.dy * way.dy, 1), 0), 1)
            return hypot(point.x - start.x - way.dx * share, point.y - start.y - way.dy * share) < words
        }
    }

    /// How far a bubble pushes the others: its radius at its size now, the held one lifted (and smaller over an
    /// action).
    private func reach(_ body: Body) -> CGFloat {
        guard body.id == held else { return body.radius * body.scale }
        return (heldRadius ?? body.radius) * H.liftScale * (overAction ? H.overActionRadius : 1)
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
