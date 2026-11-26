import SwiftUI

// MARK: Globe spin (board section 23, Design A)

/// Places one bubble. On the globe, `front` is the strip position currently at the front (animatable, so
/// the bubbles roll round the curve as it changes); bubble `k` sits `(k - front) * step` radians round.
/// With 5 or fewer it sits at a fixed slot. While held it follows the finger at one standard size.
/// `push` nudges it aside when the held bubble is dragged into it.
struct GlobePlacement: ViewModifier, Animatable {
    var front: Double
    let k: Double
    let step: Double
    let lane: Double
    let center: CGPoint
    let radius: CGFloat
    let onGlobe: Bool
    let fixed: CGPoint
    let held: Bool
    let heldAt: CGPoint?
    let heldScale: CGFloat
    let push: CGSize

    var animatableData: Double {
        get { front }
        set { front = newValue }
    }

    func body(content: Content) -> some View {
        let rest = onGlobe ? Globe.place(theta: (k - front) * step, phi: 0, lane: lane, center: center, radius: radius)
                           : Globe.Place(point: fixed, scale: 1, opacity: 1, depth: 0)
        let point = held ? (heldAt ?? rest.point) : rest.point
        return content
            .scaleEffect(held ? heldScale : rest.scale)
            .opacity(held ? 1 : rest.opacity)
            .position(point)
            .offset(held ? .zero : push)
            .zIndex(held ? 100 : rest.depth)
            .allowsHitTesting(held || rest.opacity > 0.5)
    }
}

/// The squash and stretch of a liquid bubble when it's picked up, let go or bumped.
struct Squash: Equatable {
    var x: CGFloat = 1
    var y: CGFloat = 1
}

enum Globe {
    struct Place { let point: CGPoint; let scale: CGFloat; let opacity: Double; let depth: Double }

    /// `lane` is the height of the space the bubbles live in. The height a bubble sits at depends on where
    /// it is on the globe, not on which bubble it is, so every resting position is the same clean cluster:
    /// the front one in the middle, the next ones up a little, the outer ones lower down.
    static func place(theta: Double, phi: Double, lane: Double, center: CGPoint, radius: CGFloat) -> Place {
        let a = theta + phi
        let depth = cos(a)                       // 1 in front, -1 behind
        let front = (depth + 1) / 2              // 0...1
        // Spread the near ones out and pull the outer ones in, so nothing hugs the screen edges.
        let s = sin(a)
        let x = center.x + radius * CGFloat((s < 0 ? -1 : 1) * pow(abs(s), 0.7))
        let d = abs(a) / (.pi / 5)               // bubbles away from the front
        let heights: [Double] = [0, -0.38, 0.3, 0.3]
        let i = min(Int(d), 2)
        let f = min(d - Double(i), 1)
        let eased = f * f * (3 - 2 * f)
        let y = center.y + CGFloat((heights[i] + (heights[i + 1] - heights[i]) * eased) * lane)
        // Mid-way between resting spots a bubble shrinks a little, so passing bubbles don't pile up.
        let between = abs(d - d.rounded())
        let scale = (0.6 + 0.45 * CGFloat(front * front)) * CGFloat(1 - 0.1 * sin(between * .pi))
        let opacity = max(0, min(1, (depth + 0.15) * 2.2))
        return Place(point: CGPoint(x: x, y: y), scale: scale, opacity: opacity, depth: depth)
    }
}

// MARK: Shake (all clear anticipation)

/// Trembles a view: `amount` is how far it moves, `travel` drives the wobble (animate it linearly).
struct Shake: GeometryEffect {
    var amount: CGFloat
    var travel: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(amount, travel) }
        set { amount = newValue.first; travel = newValue.second }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let a = travel * .pi * 2
        return ProjectionTransform(CGAffineTransform(translationX: amount * sin(a), y: amount * 0.6 * cos(a * 1.37)))
    }
}

// MARK: Particle burst

/// A burst of stars and sparks that fly out, fall a little, spin, twinkle and fade.
struct ParticleBurst: View {
    let origin: CGPoint
    let count: Int
    let power: CGFloat
    let colors: [Color]
    private let start = Date()
    private let particles: [Particle]

    struct Particle {
        let angle: Double, speed: Double, size: CGFloat, spin: Double, life: Double, star: Bool, color: Int, twinkle: Double
    }

    init(origin: CGPoint, count: Int, power: CGFloat, colors: [Color]) {
        self.origin = origin
        self.count = count
        self.power = power
        self.colors = colors
        particles = (0..<count).map { i in
            Particle(angle: Double(i) / Double(count) * 2 * .pi + Double.random(in: -0.25...0.25),
                     speed: Double.random(in: 0.55...1.0),
                     size: CGFloat.random(in: 7...17),
                     spin: Double.random(in: -6...6),
                     life: Double.random(in: 0.8...1.3),
                     star: i % 3 != 0,
                     color: i % colors.count,
                     twinkle: Double.random(in: 0...6))
        }
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { gc, _ in
                let t = timeline.date.timeIntervalSince(start)
                gc.addFilter(.shadow(color: .white.opacity(0.8), radius: 4))
                for p in particles where t < p.life {
                    let k = t / p.life
                    let travel = power * CGFloat(p.speed) * CGFloat(1 - pow(1 - min(t / 0.45, 1), 3))
                    let fall = CGFloat(140 * t * t)
                    let pt = CGPoint(x: origin.x + cos(p.angle) * travel, y: origin.y + sin(p.angle) * travel + fall)
                    let alpha = (1 - k) * (0.65 + 0.35 * sin(t * 28 + p.twinkle))
                    let s = p.size * CGFloat(1 - 0.4 * k)
                    var g = gc
                    g.translateBy(x: pt.x, y: pt.y)
                    g.rotate(by: .radians(p.spin * t))
                    g.opacity = alpha
                    let path = p.star ? Self.star(s) : Path(ellipseIn: CGRect(x: -s / 4, y: -s / 4, width: s / 2, height: s / 2))
                    g.fill(path, with: .color(colors[p.color]))
                }
            }
        }
        .allowsHitTesting(false)
    }

    static func star(_ size: CGFloat) -> Path {
        var path = Path()
        for i in 0..<10 {
            let r = i.isMultiple(of: 2) ? size / 2 : size / 4.6
            let a = Double(i) * .pi / 5 - .pi / 2
            let p = CGPoint(x: cos(a) * r, y: sin(a) * r)
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }
}

/// A ring that pushes out from the burst and fades.
struct Shockwave: View {
    let origin: CGPoint
    let color: Color
    @State private var out = false

    var body: some View {
        Circle()
            .stroke(color, lineWidth: out ? 1 : 6)
            .frame(width: 60, height: 60)
            .scaleEffect(out ? 4.5 : 0.3)
            .opacity(out ? 0 : 0.9)
            .position(origin)
            .onAppear { withAnimation(.easeOut(duration: 0.6)) { out = true } }
            .allowsHitTesting(false)
    }
}

// MARK: Stars flying into the star chip

/// Moves a view along a curve from `from` to `to` as `progress` goes 0 → 1.
struct ArcFly: GeometryEffect {
    var progress: CGFloat
    let from: CGPoint
    let to: CGPoint
    let lift: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let control = CGPoint(x: (from.x + to.x) / 2 + lift * 0.4, y: min(from.y, to.y) - lift)
        let t = progress, u = 1 - t
        let x = u * u * from.x + 2 * u * t * control.x + t * t * to.x
        let y = u * u * from.y + 2 * u * t * control.y + t * t * to.y
        let scale = 1 + 0.5 * sin(t * .pi) - 0.4 * t
        return ProjectionTransform(CGAffineTransform(translationX: x - size.width / 2, y: y - size.height / 2)
            .scaledBy(x: scale, y: scale))
    }
}

struct FlyingStar: Identifiable {
    let id = UUID()
    let from: CGPoint
    let delay: Double
    let lift: CGFloat
    var landed = false
}

struct FlyingStarView: View {
    let star: FlyingStar
    let to: CGPoint
    let duration: Double
    let onLand: () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: 18))
            .foregroundStyle(Palette.gold)
            .shadow(color: .white, radius: 3)
            .modifier(ArcFly(progress: progress, from: star.from, to: to, lift: star.lift))
            .opacity(progress >= 1 ? 0 : 1)
            .allowsHitTesting(false)
            .task {
                try? await Task.sleep(for: .seconds(star.delay))
                withAnimation(.easeIn(duration: duration)) { progress = 1 }
                try? await Task.sleep(for: .seconds(duration))
                onLand()
            }
    }
}

// MARK: Drift

/// A slow, gentle float so the bubbles feel alive. Each bubble gets its own pace from `seed`.
struct Drift: ViewModifier {
    let on: Bool
    let seed: Int

    func body(content: Content) -> some View {
        let duration = 2.4 + Double(seed % 7) * 0.25
        let dx = CGFloat(seed % 3) - 1
        return content.phaseAnimator([false, true]) { view, up in
            view.offset(x: on ? (up ? dx * 1.5 : -dx) : 0, y: on ? (up ? -3 : 2) : 0)
        } animation: { _ in
            .easeInOut(duration: duration)
        }
    }
}

// MARK: Flatten

/// Draws a bubble once into a single image, so moving it costs almost nothing.
/// Only for the board's drawn glass: Apple's Liquid Glass has to stay live.
struct Flatten: ViewModifier {
    let on: Bool
    @ViewBuilder func body(content: Content) -> some View {
        // Padding first so the shadow and the time ring aren't clipped to a square.
        if on { content.padding(30).drawingGroup().padding(-30) } else { content }
    }
}

// MARK: Orbit (all clear)

/// Places a face on a circle round the centre. Animating `angle` and `radius` together swirls it round
/// and, as the radius shrinks, spirals it into the middle.
struct Orbit: GeometryEffect {
    var angle: Double
    var radius: CGFloat
    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(angle, radius) }
        set { angle = newValue.first; radius = newValue.second }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: radius * CGFloat(cos(angle)), y: radius * CGFloat(sin(angle))))
    }
}
