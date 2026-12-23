import CoreGraphics
import Foundation
import NudgeUI

/// Five or more bubbles on Today scroll sideways (spec F3), ported from the motion prototype's Sim: four in view, the
/// next peeking in half off the right edge, free and weightless scrolling with momentum and soft ends, landing on a
/// bubble. `scroll` counts bubbles: at 1 (the start) the first bubble on the strip is the one to the left of the front
/// one. Plain numbers, with no SwiftUI, so a test can step it; `BubbleMotion` runs it once a frame and hands its spots to
/// `BubblePhysics`, which the bubbles follow.
struct BubbleStrip {
    /// Where the strip lays bubbles out, in the board's points: its width, and the height above the floor.
    var zone: CGSize
    /// The bubbles on the strip, left to right.
    private(set) var order: [String] = []
    private(set) var scroll: Double = 1
    /// Until someone scrolls once, the peeking bubble nudges in now and then and the "N more" pill shows. The view keeps
    /// whether anyone ever has, so it's set false for a strip made after that.
    var teasing = true
    /// Reduce Motion: no nudging in and no drift, and a scroll or a glide ends at its place at once.
    var still = false

    private var velocity: Double = 0
    private var dragging = false
    private var dragStart: Double = 1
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

    init(zone: CGSize) { self.zone = zone }

    var minScroll: Double { 1 }
    var maxScroll: Double { Double(max(order.count - 3, 1)) }
    /// Near the start, the pill under the bubbles reads "N more"; scrolled on from it, "Back to start".
    var atStart: Bool { scroll <= minScroll + 0.4 }
    /// Right at the start or the end, not just near it: a swipe that way goes on to change day (spec Q25).
    var atFirst: Bool { scroll <= minScroll + 0.05 }
    var atLast: Bool { scroll >= maxScroll - 0.05 }
    /// At the end.
    var atEnd: Bool { maxScroll > minScroll && scroll >= maxScroll - 0.4 }
    /// Still gliding or landing, or let go between two bubbles: the board needs full frame rate.
    var moving: Bool {
        dragging || goal != nil || landing != nil || velocity != 0 || scroll != scroll.rounded() || scroll < minScroll
            || scroll > maxScroll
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
        if glideToStart {
            glide(to: minScroll)
        } else {
            // A shorter strip: where it's headed comes within the new ends too.
            scroll = min(max(scroll, minScroll), maxScroll)
            goal = goal.map { min(max($0, minScroll), maxScroll) }
            landing = landing.map { min(max($0, minScroll), maxScroll) }
        }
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
        velocity = min(max(units, -6), 6)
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
        goal = min(max(target, minScroll), maxScroll)
        landing = nil
    }

    /// Moves on by `dt` seconds: momentum that fades, then a soft landing on a bubble; past an end it eases back.
    mutating func step(_ dt: Double) {
        clock += dt
        guard !dragging else { return }
        // Reduce Motion: no glide, coasting or spring; it's at its place in one frame.
        if still { return land(on: goal ?? min(max(scroll.rounded(), minScroll), maxScroll)) }
        if let g = goal {
            velocity += ((g - scroll) * 30 - velocity * 9) * dt
            scroll += velocity * dt
            if abs(g - scroll) < 0.002 && abs(velocity) < 0.01 { land(on: g) }
        } else if scroll < minScroll || scroll > maxScroll {
            // Past an end it stops and eases back, with no fling the other way.
            let end = scroll < minScroll ? minScroll : maxScroll
            velocity = 0
            scroll += (end - scroll) * (1 - exp(-10 * dt))
            if abs(end - scroll) < 0.002 { scroll = end }
        } else if let rest = landing ?? (abs(velocity) < 1.2 ? min(max(scroll.rounded(), minScroll), maxScroll) : nil) {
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
        var x = w * CGFloat(0.39 + 0.195 * d)
        // The peeking bubble nudges in every few seconds and settles back, as if asking to be pulled in.
        if teasing, !still, d > 2.5, d < 3.6 {
            let cycle = clock.truncatingRemainder(dividingBy: 3.2)
            x -= CGFloat(cycle < 0.8 ? sin(cycle / 0.8 * .pi) : 0) * 26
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
        let hash = id.unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 }
        return 0.5 - row + 2 * row * CGFloat(hash % 1000) / 999
    }
}
