import SwiftUI
import QuartzCore

/// Redraws its content each time `model` changes, without redrawing the view that holds the model. Today draws the
/// bubbles' physics and the frame counter through this, since both change every frame.
struct Observing<Model: ObservableObject, Content: View>: View {
    @ObservedObject var model: Model
    @ViewBuilder var content: () -> Content

    init(_ model: Model, @ViewBuilder content: @escaping () -> Content) {
        self.model = model
        self.content = content
    }

    var body: some View { content() }
}

/// Soft physics for the bubbles, so they feel like they float in liquid instead of sliding on rails.
///
/// Every bubble springs gently toward a target spot, and overlapping bubbles push each other apart.
/// Scrolling only moves the targets sideways (with momentum and soft ends); the bubbles follow on their own,
/// so new ones drift in from the edge and nudge their way into place. While a bubble is held it becomes
/// a solid obstacle at the finger that the others make room for; let go and it floats back.
@MainActor final class Sim: NSObject, ObservableObject {
    struct Node {
        var p: CGPoint
        var v = CGVector.zero
        var scale: CGFloat
        var opacity: Double
    }

    @Published private(set) var nodes: [UUID: Node] = [:]
    @Published private(set) var scroll: Double = 1
    /// Until someone scrolls once, the peeking bubble keeps nudging in and a "more" pill shows.
    @Published var teaseMore = true

    // Set by the view
    var order: [UUID] = [] {                          // left-to-right along the strip
        didSet {
            for id in order where peekHeights[id] == nil { peekHeights[id] = .random(in: 0.17...0.74) }
            wake()
        }
    }
    /// Each bubble's own height on the right edge for when it's the one peeking in, picked once, so the
    /// next one doesn't always peek in at the bottom right (founder, 2026-11-27). The range runs from the
    /// top row to the bottom row, so it only moves a little up or down as it comes in.
    private var peekHeights: [UUID: CGFloat] = [:]
    /// Switching days: the new day's bubbles appear already in place (the board slides in with them)
    /// instead of growing in.
    var snapNew = false
    var fixedSlots: [UUID: (CGPoint, CGFloat)]?       // 5 or fewer: fixed spots and sizes instead of a strip
    var zone: CGSize = .zero { didSet { wake() } }
    var base: CGFloat = 158
    var held: UUID? { didSet { wake() } }
    /// Holding or celebrating: the other bubbles shrink a little and rise, clearing the stage.
    var staged = false { didSet { wake() } }
    var heldPoint: CGPoint? { didSet { wake() } }
    var heldRadius: CGFloat = 75
    var floatOn = true
    var stiffness: Double = 40
    var damping: Double = 9
    /// The landing on a bubble after a scroll, as a spring: how long it takes and how damped it is
    /// (1 lands with no bounce; lower bounces more). Set from the tuning panel.
    var settleResponse: Double = 0.2
    var settleDamping: Double = 0.7
    var onEnd: (() -> Void)?                          // a soft bump when scrolling hits an end

    /// Four in view: one to the left of the front one and two to the right (the start shows the first four).
    var minScroll: Double { 1 }
    var maxScroll: Double { Double(max(order.count - 3, 1)) }

    private var link: CADisplayLink?
    private var scrollVel: Double = 0
    private var dragging = false
    private var dragStart: Double = 1
    private var goal: Double?
    private var bumpedEnd = false
    private var clock: Double = 0

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func wake() { link?.isPaused = false }

    // MARK: Scrolling

    func dragBegan() {
        dragging = true
        teaseMore = false
        dragStart = scroll
        goal = nil
        bumpedEnd = false
        wake()
    }

    /// `units` is how many bubbles the finger has moved the strip (positive shows the ones to the right).
    func dragChanged(_ units: Double) {
        var s = dragStart + units
        if s < minScroll { s = minScroll - (minScroll - s) * 0.3; bumpEnd() }
        if s > maxScroll { s = maxScroll + (s - maxScroll) * 0.3; bumpEnd() }
        scrollVel = (s - scroll) * 60
        scroll = s
        wake()
    }

    func dragEnded(velocity units: Double) {
        dragging = false
        // A hard flick glides a few bubbles at most, never the whole strip.
        scrollVel = min(max(units, -6), 6)
        wake()
    }

    /// Glide to a strip position (back to the start, or after a bubble is done).
    func glide(to target: Double) {
        goal = min(max(target, minScroll), maxScroll)
        wake()
    }

    private func bumpEnd() {
        if !bumpedEnd { bumpedEnd = true; onEnd?() }
    }

    // MARK: Targets

    /// Where bubble `k` wants to be: a gentle zigzag along the strip. As a bubble nears the middle it drifts
    /// toward the middle height and grows, so the one in the middle is the biggest and most central.
    /// Where strip position `k` rests when the strip is scrolled to `at` (no float).
    func spot(_ k: Int, at: Double) -> CGPoint {
        let saved = (scroll, floatOn)
        scroll = at
        floatOn = false
        let p = target(k).0
        scroll = saved.0
        floatOn = saved.1
        return p
    }

    private func target(_ k: Int) -> (CGPoint, CGFloat, Double) {
        let w = zone.width, h = zone.height
        let d = Double(k) - scroll
        let ad = abs(d)
        // Four in view, two rows: each bubble keeps its own row (odd up, even down), so scrolling slides them
        // sideways. The front one is biggest and drifts part-way to the middle height. The next one sits
        // half off the right edge at its own height (and, once you've scrolled, the previous one half off
        // the left), so it's clear there's more.
        let row: CGFloat = (k % 2 == 1 ? -0.33 : 0.24) * h
        let toMiddle = CGFloat(max(0, 1 - ad)) * 0.5
        var x = w * CGFloat(0.39 + 0.195 * d)
        // The peeking bubble nudges in every few seconds and settles back, as if asking to be pulled in.
        if teaseMore, d > 2.5, d < 3.6 {
            let cycle = clock.truncatingRemainder(dividingBy: 3.2)
            let nudge = cycle < 0.8 ? sin(cycle / 0.8 * .pi) : 0
            x -= CGFloat(nudge) * 26
        }
        let drift = floatOn ? CGFloat(sin(clock * 0.7 + Double(k) * 1.7)) * 4 : 0
        var y = h * 0.5 + row * (1 - toMiddle) + drift
        if d > 2, k < order.count, let peekY = peekHeights[order[k]] {
            let f = CGFloat(min(d - 2, 1))
            y += (h * peekY - y + drift) * f
        }
        var scale = CGFloat(1.08 - 0.16 * min(ad, 1) - 0.02 * max(0, ad - 1))
        let opacity = d >= -2.2 && d <= 3.2 ? 1 : max(0, 1 - (min(abs(d + 2.2), abs(d - 3.2))) * 2)
        // While a bubble is held, the rest shrink a little and drift up, leaving the bottom clear for the drops.
        if staged {
            scale *= 0.78
            y = y * 0.72
        }
        return (CGPoint(x: x, y: y), scale, opacity)
    }

    // MARK: The step

    @objc private func tick(_ l: CADisplayLink) {
        let dt = min(l.targetTimestamp - l.timestamp, 1.0 / 30)
        clock += dt
        stepScroll(dt)

        var targets: [UUID: (CGPoint, CGFloat, Double)] = [:]
        if let fixedSlots {
            for (id, slot) in fixedSlots {
                let drift = floatOn ? CGFloat(sin(clock * 0.7 + Double(slot.0.x) * 0.05)) * 4 : 0
                targets[id] = (CGPoint(x: slot.0.x, y: slot.0.y + drift), slot.1 / base, 1)
            }
        } else {
            for (k, id) in order.enumerated() { targets[id] = target(k) }
        }

        var next = nodes.filter { targets[$0.key] != nil }
        var madeNew = false
        var moving = dragging || goal != nil || abs(scrollVel) > 0.01 || held != nil || floatOn

        // Springs toward the targets (bubbles that are new appear at their spot and grow in).
        for (id, tg) in targets {
            if next[id] == nil { madeNew = true }
            var n = next[id] ?? (snapNew ? Node(p: tg.0, scale: tg.1, opacity: tg.2) : Node(p: tg.0, scale: 0.2, opacity: 0))
            if id == held {
                // The held bubble never drifts with the others: it stays where it was picked up
                // until the finger moves it.
                if let hp = heldPoint { n.p = hp }
                n.v = .zero
            } else {
                let ax = stiffness * (tg.0.x - n.p.x) - damping * n.v.dx
                let ay = stiffness * (tg.0.y - n.p.y) - damping * n.v.dy
                n.v.dx += ax * dt
                n.v.dy += ay * dt
                n.p.x += n.v.dx * dt
                n.p.y += n.v.dy * dt
            }
            let ease = CGFloat(1 - exp(-8 * dt))
            n.scale += (tg.1 - n.scale) * ease
            n.opacity += (tg.2 - n.opacity) * Double(ease)
            next[id] = n
            if hypot(n.v.dx, n.v.dy) > 2 { moving = true }
        }

        // Soft collisions: overlapping bubbles push each other apart; the held bubble is solid.
        let ids = Array(next.keys)
        for _ in 0..<3 {
            for i in 0..<ids.count {
                for j in (i + 1)..<ids.count {
                    let a = ids[i], b = ids[j]
                    guard var na = next[a], var nb = next[b], na.opacity > 0.05, nb.opacity > 0.05 else { continue }
                    let ra = a == held ? heldRadius : base * na.scale / 2
                    let rb = b == held ? heldRadius : base * nb.scale / 2
                    let dx = nb.p.x - na.p.x, dy = nb.p.y - na.p.y
                    let dist = max(hypot(dx, dy), 0.5)
                    let overlap = (ra + rb) * 0.94 - dist
                    guard overlap > 0 else { continue }
                    let nx = dx / dist, ny = dy / dist
                    let wa: CGFloat = a == held ? 0 : (b == held ? 1 : 0.5)
                    let wb: CGFloat = b == held ? 0 : (a == held ? 1 : 0.5)
                    na.p.x -= nx * overlap * wa * 0.5
                    na.p.y -= ny * overlap * wa * 0.5
                    nb.p.x += nx * overlap * wb * 0.5
                    nb.p.y += ny * overlap * wb * 0.5
                    next[a] = na
                    next[b] = nb
                }
            }
        }

        nodes = next
        if madeNew { snapNew = false }
        // Busy: full speed. Only floating: 30 fps is plenty and saves battery. Nothing moving: stop.
        let busy = dragging || goal != nil || abs(scrollVel) > 0.01 || held != nil
            || next.values.contains { hypot($0.v.dx, $0.v.dy) > 6 }
        let range = busy ? CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) : CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        if l.preferredFrameRateRange != range { l.preferredFrameRateRange = range }
        if !moving { l.isPaused = true }
    }

    private func stepScroll(_ dt: Double) {
        guard !dragging else { return }
        if let g = goal {
            scrollVel += ((g - scroll) * 30 - scrollVel * 9) * dt
            if abs(g - scroll) < 0.002 && abs(scrollVel) < 0.01 { scroll = g; scrollVel = 0; goal = nil }
        } else {
            // Momentum that fades out. Past an end it stops and eases back (no fling back the other way),
            // then a gentle settle on a bubble.
            if scroll < minScroll || scroll > maxScroll {
                let end = scroll < minScroll ? minScroll : maxScroll
                scrollVel = 0
                scroll += (end - scroll) * (1 - exp(-10 * dt))
                if abs(end - scroll) < 0.002 { scroll = end }
                return
            } else if abs(scrollVel) < 1.2 {
                let rest = min(max(scroll.rounded(), minScroll), maxScroll)
                let k = pow(2 * .pi / settleResponse, 2)
                let c = 4 * .pi * settleDamping / settleResponse
                // A stiff spring, so it steps in small slices to stay steady at any frame rate.
                let steps = 4
                let h = dt / Double(steps)
                for _ in 0..<steps {
                    scrollVel += ((rest - scroll) * k - scrollVel * c) * h
                    scroll += scrollVel * h
                }
                if abs(rest - scroll) < 0.002 && abs(scrollVel) < 0.01 { scroll = rest; scrollVel = 0 }
                return
            } else {
                scrollVel *= pow(0.12, dt)
            }
        }
        scroll += scrollVel * dt
    }
}
