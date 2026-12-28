import SwiftUI

/// The big star on the flame and stars page (Tim, 2026-12-26: "maybe a little tilt or something"): it wiggles once as it's
/// picked, then tilts slowly from side to side, with a glint near its tip every few seconds. With Reduce Motion on it's the
/// still star.
struct TiltingStar: View {
    /// It's the picked tile; it settles to a standstill over half a second when it isn't.
    let moves: Bool
    @ScaledMetric private var size: CGFloat
    /// The page takes about 0.3 s to come up.
    @State private var pickedAt = Date.now.addingTimeInterval(0.3)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown
    @Environment(\.artMoment) private var moment

    init(size: CGFloat, moves: Bool) {
        self.moves = moves
        _size = ScaledMetric(wrappedValue: size, relativeTo: .callout)
    }

    var body: some View {
        if reduceMotion {
            RainbowStar(size: size, relativeTo: nil)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !shown || !moves)) { timeline in
                TiltingStarFrame(
                    size: size, time: moment ?? timeline.date.timeIntervalSinceReferenceDate,
                    since: moment == nil ? timeline.date.timeIntervalSince(pickedAt) : 99, amount: moves ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.5), value: moves)
            .onChange(of: moves) { _, now in if now { pickedAt = .now } }
            .accessibilityHidden(true)
        }
    }
}

/// One moment of the tilting star (the motion prototype's `TiltingStar`).
private struct TiltingStarFrame: View, @MainActor Animatable {
    let size: CGFloat
    let time: TimeInterval
    /// Since it was picked.
    let since: TimeInterval
    /// 1 moves, 0 stands still.
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    var body: some View {
        let tilt = amount * sin(time * 2 * .pi / 3.6)
        let hello = since > 0 && since < 1.1 ? amount * sin(since * .pi * 3) * pow(1 - since / 1.1, 1.5) : 0
        let breath = amount * (0.5 + 0.5 * sin(time * 1.7))
        let cycle = time.truncatingRemainder(dividingBy: 3.6)
        let glint = cycle < 0.6 ? amount * sin(cycle / 0.6 * .pi) : 0
        let k = size / 58
        ZStack {
            RainbowStar(size: size, relativeTo: nil)
                .scaleEffect(1 + 0.02 * breath)
                .shadow(color: Color(hex: 0xFF73BF).opacity(0.16 + 0.14 * breath), radius: (7 + 3 * breath) * k)
            Image(systemName: "sparkle").font(.system(size: 17 * k, weight: .bold)).foregroundStyle(.white)
                .shadow(color: .white, radius: 3 * k).scaleEffect(0.3 + 0.8 * glint).opacity(glint)
                .offset(x: k, y: -20 * k)
        }
        .rotationEffect(.degrees(6 * tilt + 13 * hello))
        .rotation3DEffect(.degrees(12 * tilt), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .frame(width: size, height: size)
    }
}

#Preview("The star, picked and not") {
    HStack(spacing: 40) {
        TiltingStar(size: 58, moves: true)
        TiltingStar(size: 58, moves: false)
    }
    .padding(40).nudgeSoftPage()
}
