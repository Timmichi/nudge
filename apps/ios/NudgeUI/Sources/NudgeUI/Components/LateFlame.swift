import SwiftUI

/// How a flame burns while someone is late (Tim, 2026-12-26: "the flame should not turn gray … fading or flickering, or
/// maybe losing color a little bit"): lower and paler on each of the two late days, and every couple of seconds it nearly
/// goes out and catches again. `daysLate` is a number between the days while it changes from one to the next.
struct LateFlame: Equatable {
    var daysLate: Double

    var size: Double { by(1, 0.9, 0.76) }
    var colour: Double { by(1, 0.72, 0.5) }
    var opacity: Double { by(1, 0.92, 0.72) }
    var glow: Double { by(1, 0.5, 0.2) }
    var wisps: Double { by(1, 0.6, 0.4) }
    /// The number beside it, which fades a little.
    var number: Double { by(1, 0.72, 0.5) }

    /// How low it burns at `time`: 0 most of the time, then two quick dips, close together.
    func gutter(at time: TimeInterval) -> Double {
        let q = time.truncatingRemainder(dividingBy: 2.3)
        func dip(_ at: Double, _ width: Double) -> Double { exp(-pow((q - at) / width, 2)) }
        return min(1, dip(0.7, 0.09) + 0.7 * dip(1, 0.07)) * by(0, 0.55, 1)
    }

    /// The value for how late it is; it burns no lower after the second day.
    private func by(_ healthy: Double, _ one: Double, _ two: Double) -> Double {
        let late = min(max(daysLate, 0), 2)
        return late < 1 ? healthy + (one - healthy) * late : one + (two - one) * (late - 1)
    }
}

/// Draws a flame as low, pale and faint as `late` says, and lower still as it gutters.
struct BurningLow: ViewModifier {
    let late: LateFlame
    /// From `LateFlame.gutter`, 0 when it stands still.
    let low: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1 - 0.1 * low, y: 1 - 0.3 * low, anchor: .bottom)
            .rotationEffect(.degrees(4 * low), anchor: .bottom)
            .scaleEffect(late.size, anchor: .bottom)
            .saturation(late.colour - 0.12 * low)
            .opacity(late.opacity - 0.3 * low)
    }
}

/// The big flame on the flame and stars page: one slow breath every 2.8 s, a small lean, and thin wisps that curl off its
/// tip. It flares once as the page opens. With Reduce Motion on, or once it's out, it stands still with no wisps.
struct BreathingFlame: View {
    let days: Int
    let daysLate: Int
    let grey: Bool
    /// It's the picked tile; it settles to a standstill over half a second when it isn't.
    let moves: Bool
    @ScaledMetric private var size: CGFloat
    @State private var openedAt = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown
    @Environment(\.artMoment) private var moment

    init(days: Int, size: CGFloat, daysLate: Int, grey: Bool, moves: Bool) {
        self.days = days
        self.daysLate = daysLate
        self.grey = grey
        self.moves = moves
        _size = ScaledMetric(wrappedValue: size, relativeTo: .callout)
    }

    var body: some View {
        if grey || days == 0 || reduceMotion {
            FlameAtRest(days: days, daysLate: daysLate, grey: grey, size: size)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !shown || !moves)) { timeline in
                BreathingFlameFrame(
                    tier: .init(days: days), size: size,
                    time: moment ?? timeline.date.timeIntervalSinceReferenceDate,
                    // The page takes about 0.3 s to come up.
                    since: moment == nil ? timeline.date.timeIntervalSince(openedAt) - 0.3 : 99,
                    late: LateFlame(daysLate: Double(daysLate)), amount: moves ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.5), value: moves)
            .animation(.easeInOut(duration: 0.8), value: daysLate)
            .accessibilityHidden(true)
        }
    }
}

/// The flame standing still: out, not lit yet, or with Reduce Motion on.
private struct FlameAtRest: View {
    let days: Int
    let daysLate: Int
    let grey: Bool
    let size: CGFloat

    var body: some View {
        let tier = StreakFlame.Tier(days: days, grey: grey)
        let late = LateFlame(daysLate: Double(grey ? 0 : daysLate))
        FlameArt(tier: tier, size: size, core: CGSize(width: 1, height: 1), lean: 0)
            .modifier(BurningLow(late: late, low: 0))
            .shadow(color: tier.glow.opacity(grey || days == 0 ? 0 : 0.5 * late.glow), radius: size * 0.22)
            .saturation(grey ? 0 : days == 0 ? 0.2 : 1)
            .opacity(days == 0 && !grey ? 0.5 : 1)
            .accessibilityHidden(true)
    }
}

/// One moment of the breathing flame (the motion prototype's `BreathingFlame`).
private struct BreathingFlameFrame: View, @MainActor Animatable {
    let tier: StreakFlame.Tier
    let size: CGFloat
    let time: TimeInterval
    /// Since the page opened.
    let since: TimeInterval
    var late: LateFlame
    /// 1 moves, 0 stands still.
    var amount: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(late.daysLate, amount) }
        set { (late.daysLate, amount) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let breath = amount * sin(time * 2 * .pi / 2.8)
        let lick = amount * (sin(time * 4.1) * 0.6 + sin(time * 6.7 + 1.3) * 0.4)
        let flare = since > 0 && since < 1 ? amount * sin(since * .pi) * (1 - since) : 0
        let low = amount * late.gutter(at: time)
        ZStack {
            ForEach(0..<4, id: \.self) { wisp($0) }.opacity(amount * late.wisps)
            FlameArt(
                tier: tier, size: size,
                core: CGSize(width: 1 - 0.05 * lick, height: 1 + 0.1 * lick + 0.05 * breath - 0.4 * low), lean: 4 * lick
            )
            .scaleEffect(x: 1 - 0.025 * breath + 0.06 * flare, y: 1 + 0.055 * breath + 0.22 * flare, anchor: .bottom)
            .rotationEffect(.degrees(2.2 * lick), anchor: .bottom)
            .modifier(BurningLow(late: late, low: low))
            .shadow(
                color: tier.glow.opacity((0.5 + 0.16 * breath + 0.3 * flare) * late.glow * (1 - low)),
                radius: size * (0.22 + 0.05 * breath + 0.1 * flare))
        }
        .frame(width: size, height: size)
    }

    /// One of the four thin wisps, each a quarter of the way behind the last: it rises, curls and fades.
    private func wisp(_ i: Int) -> some View {
        let q = (time / 3.4 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1)
        let side = [-0.17, 0.2, 0.02, -0.3][i]
        let k = size / 58
        return Wisp()
            .fill(LinearGradient(colors: [tier.spark, tier.spark.opacity(0.35)], startPoint: .bottom, endPoint: .top))
            .frame(width: 5 * k, height: 20 * k)
            .scaleEffect(1 - 0.35 * q)
            .blur(radius: 0.3 + 0.9 * q)
            .rotationEffect(.degrees(14 * sin(q * 5 + Double(i) * 2)))
            .offset(
                x: size * side * (1 - 0.35 * q) + 4 * k * sin(q * 5 + Double(i) * 1.7), y: -size * 0.2 - 23 * k * q
            )
            .opacity(0.95 * sin(min(1, q * 1.15) * .pi))
    }
}

/// A thin curl, wide at its foot.
private struct Wisp: Shape {
    func path(in r: CGRect) -> Path {
        let foot = CGPoint(x: r.midX, y: r.maxY)
        let tip = CGPoint(x: r.midX + 0.3 * r.width, y: r.minY)
        return Path { p in
            p.move(to: foot)
            p.addCurve(
                to: tip, control1: CGPoint(x: r.minX - 0.6 * r.width, y: r.maxY - 0.4 * r.height),
                control2: CGPoint(x: r.midX + 0.2 * r.width, y: r.minY + 0.35 * r.height))
            p.addCurve(
                to: foot, control1: CGPoint(x: r.maxX + 0.5 * r.width, y: r.minY + 0.4 * r.height),
                control2: CGPoint(x: r.maxX + 0.2 * r.width, y: r.maxY - 0.35 * r.height))
            p.closeSubpath()
        }
    }
}
