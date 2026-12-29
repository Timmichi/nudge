import CoreGraphics
import Foundation
import NudgeUI

/// More bubbles than fit on Today scroll sideways (spec F3), ported from the motion prototype's Sim: free and weightless
/// scrolling with momentum and soft ends, landing on a bubble. Five or more have four in view and the next peeking in
/// half off the right edge; `scroll` counts bubbles, and at 1 (the start) the first bubble on the strip is the one to
/// the left of the front one. Bubbles too big for four to fit (`wide`) are each given the room they need instead, the
/// most important first, and at `scroll` 0 (the start) the first is at the left edge. Plain numbers, with no SwiftUI, so a test can step it; `BubbleMotion` runs it once a frame and hands its spots to
/// `BubblePhysics`, which the bubbles follow.
struct BubbleStrip {
    /// Where the strip lays bubbles out, in the board's points: its width, and the height above the floor.
    var zone: CGSize { didSet { pack() } }
    /// Today's first four don't fit together, so each bubble has the room its own size needs.
    let wide: Bool
    /// Each bubble's measured radius, for `wide`.
    var radii: [String: CGFloat] = [:] { didSet { if radii != oldValue { resize() } } }
    /// When `wide`, each bubble's circle with the strip at its start.
    private var circles: [CGRect] = []
    /// The bubbles on the strip, left to right.
    private(set) var order: [String] = []
    private(set) var scroll: Double
    /// Until someone scrolls once, the peeking bubble nudges in now and then and the "N more" pill shows. The view keeps
    /// whether anyone ever has, so it's set false for a strip made after that.
    var teasing = true
    /// Reduce Motion: no nudging in and no drift, and a scroll or a glide ends at its place at once.
    var still = false

    private var velocity: Double = 0
    private(set) var dragging = false
    private var dragStart: Double
    private var goal: Double?
    /// The bubble a landing springs to, kept until it settles: the spring's own speed never restarts the glide.
    private var landing: Double?
    private var bumped = false
    private var clock: Double = 0

    /// Landing on a bubble after a scroll: a spring of 0.2 s, damping 0.7 (spec F3).
    static let landResponse = 0.2
    static let landDamping = 0.7
    /// How far each row is from the middle, as a share of the zone's height.
    static let row: CGFloat = 0.285

    /// From one bubble to the next, as a share of the zone's width.
    static let step: CGFloat = 0.195
    /// When `wide`: clear space at the left and right ends, and how far off an end a bubble fades out.
    static let margin: CGFloat = 6
    static let fadeOver: CGFloat = 40
    /// When `wide`: how much higher or lower than the one before each bubble is, as a share of the heights it can have
    /// (the second more, to be in view), how much further right than it must it may stand, and how much of the third shows.
    static let apart: CGFloat = 0.4
    static let secondApart: CGFloat = 0.65
    static let uneven: CGFloat = 14
    static let peek: CGFloat = 90
    /// When `wide`, `scroll` counts lengths of this many points, about one bubble: the bubbles stand unevenly, and
    /// counted one by one the strip would speed up and slow down as each went by.
    static let wideUnit: CGFloat = 120
    /// When `wide`, let go: how many seconds of its speed it glides on for, and at most how far.
    static let glideFor: Double = 0.4
    static let furthestGlide: Double = 3.5
    /// When `wide`, the room a bubble not measured yet is given: about a usual one's.
    static let usualRadius: CGFloat = 100

    init(zone: CGSize, wide: Bool = false) {
        self.zone = zone
        self.wide = wide
        scroll = wide ? 0 : 1
        dragStart = scroll
    }

    var minScroll: Double { wide ? 0 : 1 }
    /// When `wide`, where the last bubble's right edge is in view: often part-way between two bubbles.
    var maxScroll: Double {
        guard wide else { return Double(max(order.count - 3, 1)) }
        return Double(max((circles.map(\.maxX).max() ?? 0) + Self.margin - zone.width, 0) / Self.wideUnit)
    }
    /// Five or more have a line under them, with the "N more" pill or the hint. Fewer need its room, and the one peeking
    /// in says there's more.
    var hasPill: Bool { order.count > 4 }
    /// How many bubbles aren't in view at the start, for the "N more" pill.
    var more: Int { wide ? circles.count(where: isOut) : max(order.count - 4, 0) }
    /// `wide`: whether a bubble isn't in view at the start. One the edge only trims still is.
    private func isOut(_ circle: CGRect) -> Bool { circle.maxX > zone.width + Self.margin }
    /// How far the finger goes to move `scroll` by one. When `wide`, the bubbles stay right under it.
    var travelPerBubble: CGFloat { wide ? Self.wideUnit : NudgeMotion.travelPerBubble }
    /// How far left the strip has gone, in points, when `wide`: every bubble goes along with it.
    var travelled: CGFloat { wide ? CGFloat(scroll) * Self.wideUnit : 0 }
    /// The place nearest to where it is now that it can stop at: a bubble, or an end.
    private var rest: Double { rest(near: scroll) }

    private func rest(near place: Double) -> Double {
        guard !wide else { return Self.nearest(to: place, of: stops) ?? minScroll }
        let bubble = min(max(place.rounded(), minScroll), maxScroll)
        return abs(maxScroll - place) < abs(bubble - place) ? maxScroll : bubble
    }
    /// `wide`: where it can stop: each bubble at the left, and the last one wholly in view.
    private var stops: [Double] { circles.indices.map(place).filter { $0 < maxScroll } + [maxScroll] }
    /// `wide`: how far the strip goes to have bubble `k` at the left.
    private func place(_ k: Int) -> Double { Double((circles[k].minX - circles[0].minX) / Self.wideUnit) }
    private static func nearest(to place: Double, of stops: [Double]) -> Double? {
        stops.min { abs($0 - place) < abs($1 - place) }
    }
    /// Near the start, the pill under the bubbles reads "N more"; scrolled on from it, "Back to start".
    var atStart: Bool { scroll <= minScroll + min(0.4, (maxScroll - minScroll) / 2) }
    /// Right at the start or the end, not just near it: a swipe that way goes on to change day (spec Q25).
    var atFirst: Bool { scroll <= minScroll + 0.05 }
    var atLast: Bool { scroll >= maxScroll - 0.05 }
    /// At the end.
    var atEnd: Bool { maxScroll > minScroll && scroll >= maxScroll - 0.4 }
    /// Still gliding or landing, or let go between two bubbles: the board needs full frame rate.
    var moving: Bool {
        dragging || goal != nil || landing != nil || velocity != 0 || scroll != rest
    }

    /// The strip's first order: the most important at the front (second from the left, the biggest), then the 4th on
    /// the left, the 2nd and 3rd on the right, then the 5th peeking in, the 6th…
    static func firstOrder(_ ids: [String]) -> [String] {
        guard ids.count > 4 else { return ids }
        return [ids[3], ids[0], ids[1], ids[2]] + ids.dropFirst(4)
    }

    /// After bubbles come or go: the most important takes the front, and each other one in view takes the open spot
    /// nearest to where it is now (`at`), for the least movement. The rest wait off to the right, most important first.
    func rearranged(_ ids: [String], at: (String) -> CGPoint?) -> [String] {
        guard ids.count > 4 else { return ids }
        let visible = Array(ids.prefix(4))
        let spots = (0..<4).map { spot($0, at: minScroll) }
        let offscreen = CGPoint(x: zone.width * 1.2, y: zone.height / 2)
        let others = Array(visible.dropFirst())
        var best = [0, 2, 3]
        var bestCost = CGFloat.infinity
        for order in [[0, 2, 3], [0, 3, 2], [2, 0, 3], [2, 3, 0], [3, 0, 2], [3, 2, 0]] {
            let cost = zip(others, order).reduce(CGFloat(0)) { sum, pair in
                let p = at(pair.0) ?? offscreen
                return sum + pow(p.x - spots[pair.1].x, 2) + pow(p.y - spots[pair.1].y, 2)
            }
            if cost < bestCost - 0.5 {
                best = order
                bestCost = cost
            }
        }
        var slots = [String](repeating: "", count: 4)
        slots[1] = visible[0]
        for (id, slot) in zip(others, best) { slots[slot] = id }
        return slots + ids.dropFirst(4)
    }

    /// New bubbles on the strip: the view lays them out (`firstOrder` or `rearranged`) and glides back to the start.
    mutating func set(_ order: [String], glideToStart: Bool) {
        self.order = order
        pack()
        if glideToStart {
            glide(to: minScroll)
        } else {
            // A shorter strip: where it's headed comes within the new ends too.
            scroll = min(max(scroll, minScroll), maxScroll)
            goal = goal.map { min(max($0, minScroll), maxScroll) }
            landing = landing.map { min(max($0, minScroll), maxScroll) }
        }
    }

    /// New sizes move the places of a `wide` strip's bubbles: wherever it is or is headed, it stays at the same bubble.
    private mutating func resize() {
        let old = circles.indices.map(place)
        pack()
        guard wide else { return }
        func moved(_ to: Double) -> Double {
            guard let left = old.lastIndex(where: { $0 <= to + 0.01 }) else { return to }
            return to + place(left) - old[left]
        }
        let from = scroll
        scroll = moved(scroll)
        dragStart += scroll - from
        goal = goal.map(moved)
    }

    // MARK: Scrolling

    mutating func dragBegan() {
        dragging = true
        teasing = false
        dragStart = scroll
        goal = nil
        landing = nil
        bumped = false
    }

    /// The finger has moved the strip `units` bubbles since it went down (positive shows the ones to the right).
    /// Returns true the first time it pushes past an end, for the one soft bump.
    mutating func dragChanged(_ units: Double) -> Bool {
        var s = dragStart + units
        var pastEnd = false
        if s < minScroll {
            s = minScroll - (minScroll - s) * 0.3
            pastEnd = true
        }
        if s > maxScroll {
            s = maxScroll + (s - maxScroll) * 0.3
            pastEnd = true
        }
        velocity = (s - scroll) * 60
        scroll = s
        guard pastEnd, !bumped else { return false }
        bumped = true
        return true
    }

    /// Let go, moving `units` bubbles a second. A hard flick glides a few bubbles at most, never the whole strip.
    mutating func dragEnded(velocity units: Double) {
        dragging = false
        guard wide else {
            velocity = min(max(units, -6), 6)
            return
        }
        // Where it will stop is settled now, so it slows down once, all the way there. Coasting first and then being
        // pulled onto the nearest bubble, it slowed, jumped and stopped.
        let glide = min(max(units * Self.glideFor, -Self.furthestGlide), Self.furthestGlide)
        // A clear flick goes on to a stop ahead, never back to the one it left.
        let ahead = stops.filter { units > 1 ? $0 > scroll : units < -1 ? $0 < scroll : true }
        let place = Self.nearest(to: scroll + glide, of: ahead) ?? rest
        goal = place
        // No faster than it can stop from there: a hard flick at an end goes a few points past it.
        let fastest = (abs(place - scroll) + 0.15) * 5
        let turnsBack = (place - scroll) * units < 0
        velocity = turnsBack ? 0 : min(max(units, -fastest), fastest)
    }

    /// A bubble was lifted: the strip stops where it is, and only settles onto the nearest bubble.
    mutating func stop() {
        velocity = 0
        goal = nil
        landing = nil
    }

    /// A swipe went on to change day: the strip stops right at its end, not past it.
    mutating func clampToEnds() {
        stop()
        scroll = min(max(scroll, minScroll), maxScroll)
    }

    /// Glides to a place on the strip: back to the start, or after a bubble is done.
    mutating func glide(to target: Double) {
        goal = wide ? rest(near: target) : min(max(target, minScroll), maxScroll)
        landing = nil
    }

    /// Moves on by `dt` seconds: momentum that fades, then a soft landing on a bubble; past an end it eases back.
    mutating func step(_ dt: Double) {
        clock += dt
        guard !dragging else { return }
        // Reduce Motion: no glide, coasting or spring; it's at its place in one frame.
        if still { return land(on: goal ?? rest) }
        // Stopped between two bubbles (one was lifted, or their sizes changed): the same soft glide.
        if wide, goal == nil, scroll != rest { goal = rest }
        if let g = goal {
            // When `wide`, a little softer: a row let go hardly ever speeds up on its way there.
            let (pull, drag) = wide ? (20.0, 8.0) : (30.0, 9.0)
            velocity += ((g - scroll) * pull - velocity * drag) * dt
            scroll += velocity * dt
            if abs(g - scroll) < 0.002 && abs(velocity) < 0.01 { land(on: g) }
        } else if scroll < minScroll || scroll > maxScroll {
            // Past an end it stops and eases back, with no fling the other way.
            let end = scroll < minScroll ? minScroll : maxScroll
            velocity = 0
            scroll += (end - scroll) * (1 - exp(-10 * dt))
            if abs(end - scroll) < 0.002 { scroll = end }
        } else if let rest = landing ?? (abs(velocity) < 1.2 ? self.rest : nil) {
            // A stiff spring, so it steps in small slices to stay steady at any frame rate.
            landing = rest
            let k = pow(2 * .pi / Self.landResponse, 2)
            let c = 4 * .pi * Self.landDamping / Self.landResponse
            let h = dt / 4
            for _ in 0..<4 {
                velocity += ((rest - scroll) * k - velocity * c) * h
                scroll += velocity * h
            }
            if abs(rest - scroll) < 0.002 && abs(velocity) < 0.01 { land(on: rest) }
        } else {
            velocity *= pow(0.12, dt)
            scroll += velocity * dt
        }
    }

    private mutating func land(on place: Double) {
        scroll = place
        velocity = 0
        goal = nil
        landing = nil
    }

    // MARK: Spots

    /// Where the bubble at strip place `k` wants to be now, how big (its share of its own size) and how visible.
    func target(_ k: Int) -> (spot: CGPoint, size: CGFloat, fade: Double) {
        if wide { return wideTarget(k) }
        let w = zone.width
        let h = zone.height
        let d = Double(k) - scroll
        let ad = abs(d)
        // Two rows, each bubble keeping its own (odd up, even down), so scrolling slides them sideways, and as far above
        // the middle as below it (Tim, 2026-12-23). The front one is biggest and drifts part-way to the middle height.
        // The next one sits half off the right edge at its own height (and, once scrolled, the one behind half off the
        // left), so it's clear there's more.
        let row = (k % 2 == 1 ? -Self.row : Self.row) * h
        let toMiddle = CGFloat(max(0, 1 - ad)) * 0.5
        var x = w * (0.39 + Self.step * CGFloat(d))
        // The peeking bubble nudges in every few seconds and settles back, as if asking to be pulled in.
        if teasing, !still, d > 2.5, d < 3.6 {
            x -= nudgeIn
        }
        var y = h * 0.5 + row * (1 - toMiddle)
        if d > 2, k < order.count {
            // Its own height on the right edge, so the next one doesn't always peek in at the bottom right.
            y += (h * Self.peekHeight(order[k]) - y) * CGFloat(min(d - 2, 1))
        }
        let size = CGFloat(1.08 - 0.16 * min(ad, 1) - 0.02 * max(0, ad - 1))
        let fade = d >= -2.2 && d <= 3.2 ? 1 : max(0, 1 - min(abs(d + 2.2), abs(d - 3.2)) * 2)
        return (CGPoint(x: x, y: y), size, fade)
    }

    /// How far in the peeking bubble has nudged now.
    private var nudgeIn: CGFloat {
        let cycle = clock.truncatingRemainder(dividingBy: 3.2)
        return CGFloat(cycle < 0.8 ? sin(cycle / 0.8 * .pi) : 0) * 26
    }

    /// `wide`: every bubble at its own size, faded only once it's off an end.
    private func wideTarget(_ k: Int) -> (spot: CGPoint, size: CGFloat, fade: Double) {
        let circle = circles[k]
        var x = circle.midX - travelled
        if teasing, !still, k == circles.firstIndex(where: isOut) { x -= nudgeIn }
        let radius = circle.width / 2
        let inView = min(x + radius, zone.width - x + radius)
        return (CGPoint(x: x, y: circle.midY), 1, Double(min(max(1 + inView / Self.fadeOver, 0), 1)))
    }

    /// `wide`: lays the bubbles out left to right, loosely scattered. Each has its own height, clearly off the one before
    /// it, and stands a little further right than it must, both from its id, so the same day always looks the same. The
    /// first is near the top; the second is wholly in view and the third peeks in, whenever a height does that.
    private mutating func pack() {
        circles = []
        guard wide else { return }
        for (k, id) in order.enumerated() {
            let r = radius(k)
            let heights = heights(k)
            guard let before = circles.last else {
                // Low enough to look scattered, high enough to leave the second its place.
                let room = order.count > 1 ? self.heights(1).upperBound - drop(1, from: Self.margin + r, r) : .infinity
                let own = heights.lowerBound + (heights.upperBound - heights.lowerBound) * 0.3 * Self.share(id)
                let y = max(min(own, room), heights.lowerBound)
                circles.append(CGRect(x: Self.margin, y: y - r, width: 2 * r, height: 2 * r))
                continue
            }
            let span = heights.upperBound - heights.lowerBound
            let share = k == 1 ? Self.secondApart : Self.apart
            let apart = max(span * share, drop(k, from: before.midX, before.width / 2))
            var y = heights.lowerBound + span * Self.share(id)
            if abs(y - before.midY) < apart {
                // To the side it's on already, or if there's no room there, to the one with more.
                let above = before.midY - heights.lowerBound
                let below = heights.upperBound - before.midY
                let goesUp = min(above, below) >= apart ? y < before.midY : above > below
                y = before.midY + (goesUp ? -min(apart, above) : min(apart, below))
            }
            // Its left edge is always past the one before's, so scrolling to a bubble always moves the strip on.
            var x = before.minX + NudgeSpace.xl + r
            for other in circles {
                let touching = r + other.width / 2
                let down = abs(y - other.midY)
                if down < touching { x = max(x, other.midX + sqrt(touching * touching - down * down)) }
            }
            x += min(Self.uneven * Self.share(id + "x"), max(furthest(k) - x, 0))
            circles.append(CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            // Room to spare beside the first two: they move in off the left edge.
            if k == 1 {
                let spare = min(max(furthest(1) - x, 0) / 2, Self.uneven)
                circles = circles.map { $0.offsetBy(dx: spare, dy: 0) }
            }
        }
    }

    private func radius(_ k: Int) -> CGFloat { radii[order[k]] ?? Self.usualRadius }

    /// `wide`: how high and how low bubble `k` can rest and still float clear of the day strip and the line under it.
    private func heights(_ k: Int) -> ClosedRange<CGFloat> {
        let top = min(radius(k) + NudgeMotion.Bubbles.floatHeight, zone.height / 2)
        return top...(zone.height - top)
    }

    /// `wide`: how far right bubble `k` may be: the second wholly in view, the third peeking in, the rest anywhere.
    private func furthest(_ k: Int) -> CGFloat {
        switch k {
        case 1: zone.width - Self.margin - radius(k)
        case 2: zone.width - Self.peek + radius(k)
        default: .infinity
        }
    }

    /// `wide`: how much higher or lower than one of radius `r` at `x` bubble `k` must be to get that far left.
    private func drop(_ k: Int, from x: CGFloat, _ r: CGFloat) -> CGFloat {
        let touching = radius(k) + r
        let across = min(max(furthest(k) - x, 0), touching)
        return sqrt(touching * touching - across * across)
    }

    /// Where strip place `k` rests with the strip at `at`.
    func spot(_ k: Int, at: Double) -> CGPoint {
        var resting = self
        resting.scroll = at
        resting.teasing = false
        return resting.target(k).spot
    }

    /// A bubble's own height when it peeks in, as a share of the zone's: between the top row and the bottom row, the
    /// same each time for the same bubble (the prototype picked it at random, once).
    static func peekHeight(_ id: String) -> CGFloat {
        0.5 - row + 2 * row * share(id)
    }

    /// A number from 0 to 1 that is a bubble's own, the same each time.
    static func share(_ id: String) -> CGFloat {
        let hash = id.unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 }
        return CGFloat(hash % 1000) / 999
    }
}
