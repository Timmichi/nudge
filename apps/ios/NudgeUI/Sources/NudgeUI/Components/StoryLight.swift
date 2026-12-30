import SwiftUI

/// The light Nudge follows, beating like a heart. It turns out to be yours. With Reduce Motion on it holds still.
public struct StoryLight: View {
    private struct Ring {
        var scale = 0.16
        var opacity = 0.0
    }

    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artMoment) private var moment

    public init(size: CGFloat = 1) { self.size = size }

    public var body: some View {
        ZStack {
            if reduceMotion || moment != nil {
                ring.scaleEffect(0.8).opacity(0.6)
                core
            } else {
                spreading(after: 0)
                spreading(after: 0.26)
                core.keyframeAnimator(initialValue: 0.8, repeating: true) { core, scale in
                    core.scaleEffect(scale)
                } keyframes: { _ in
                    LinearKeyframe(1.3, duration: 0.17, timingCurve: .easeInOut)
                    LinearKeyframe(0.9, duration: 0.17, timingCurve: .easeInOut)
                    LinearKeyframe(1.18, duration: 0.17, timingCurve: .easeInOut)
                    LinearKeyframe(0.8, duration: 0.255, timingCurve: .easeInOut)
                    LinearKeyframe(0.8, duration: 0.935)
                }
            }
        }
        .frame(width: 100, height: 100)
    }

    private var core: some View {
        Circle().fill(
            RadialGradient(
                stops: [
                    .init(color: .white, location: 0.22), .init(color: StoryColor.gold, location: 0.55),
                    .init(color: StoryColor.gold.opacity(0), location: 1),
                ], center: .center, startRadius: 0, endRadius: 15)
        )
        .frame(width: 30, height: 30)
        .background {
            Circle().fill(
                RadialGradient(
                    colors: [StoryColor.gold.opacity(0.6), StoryColor.gold.opacity(0)], center: .center,
                    startRadius: 8, endRadius: 46)
            )
            .frame(width: 92, height: 92)
        }
        .scaleEffect(size)
    }

    private var ring: some View {
        Circle().strokeBorder(StoryColor.gold, lineWidth: 2).scaleEffect(0.5 + size / 2)
    }

    private func spreading(after wait: Double) -> some View {
        ring.keyframeAnimator(initialValue: Ring(), repeating: true) { ring, now in
            ring.scaleEffect(now.scale).opacity(now.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                LinearKeyframe(0.16, duration: wait + 0.01)
                LinearKeyframe(1.1, duration: 1.265, timingCurve: .easeOut)
                LinearKeyframe(1.1, duration: 0.425 - wait)
            }
            KeyframeTrack(\.opacity) {
                LinearKeyframe(0, duration: wait)
                LinearKeyframe(0.85, duration: 0.01)
                LinearKeyframe(0, duration: 1.265, timingCurve: .easeOut)
                LinearKeyframe(0, duration: 0.425 - wait)
            }
        }
    }
}

/// Small lights that fly out from a tap, once. Nothing with Reduce Motion on.
public struct LightBurst: View {
    @State private var ways: [SprayWay]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(count: Int) {
        ways = (0..<count).map { _ in
            let angle = Double.random(in: 0..<(2 * .pi))
            let far = Double.random(in: 24...64)
            return .init(
                from: .zero, to: CGSize(width: cos(angle) * far, height: sin(angle) * far - 18),
                size: .random(in: 0.5...1.3))
        }
    }

    public var body: some View {
        if !reduceMotion { Spray(ways: ways, seconds: 0.8) { Spark() } }
    }

    private struct Spark: View {
        var body: some View {
            Circle().fill(
                RadialGradient(
                    colors: [.white, StoryColor.gold, StoryColor.gold.opacity(0)], center: .center, startRadius: 1,
                    endRadius: 9)
            )
            .frame(width: 18, height: 18)
        }
    }
}

/// A soap bubble, as Nudge plays with. Once `isPopped`, it bursts into droplets.
public struct SoapBubble: View {
    let size: CGFloat
    let isPopped: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat, isPopped: Bool = false) {
        self.size = size
        self.isPopped = isPopped
    }

    public var body: some View {
        SoapSkin(shape: Circle())
            .scaleEffect(isPopped && !reduceMotion ? 1.18 : 1)
            .opacity(isPopped ? 0 : 1)
            .animation(.easeOut(duration: 0.26), value: isPopped)
            .overlay {
                if isPopped, !reduceMotion {
                    Spray(ways: Self.drops, seconds: 0.4) {
                        Circle().fill(.white.opacity(0.95)).frame(width: 5, height: 5)
                    }
                }
            }
            .frame(width: size, height: size)
    }

    private static let drops = (0..<9).map { drop in
        let angle = Double(drop) * 2 * .pi / 9
        let way = { (far: Double) in CGSize(width: cos(angle) * far, height: sin(angle) * far) }
        return SprayWay(from: way(18), to: way(58))
    }
}

/// A bubble's see-through, rainbow film: Nudge's bubbles and the UFO's glass.
struct SoapSkin<Outline: InsettableShape>: View {
    let shape: Outline

    var body: some View {
        shape.fill(AngularGradient(colors: StoryColor.soap, center: .center, angle: .degrees(120)))
            .overlay {
                shape.fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: .white.opacity(0), location: 0.62),
                            .init(color: .white.opacity(0.34), location: 1),
                        ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
            }
            .overlay { shape.strokeBorder(.white.opacity(0.55), lineWidth: 2) }
            .overlay {
                GeometryReader { bubble in
                    let size = bubble.size
                    shine(0.85).frame(width: size.width * 0.33, height: size.height * 0.2)
                        .position(x: size.width * 0.3, y: size.height * 0.2)
                    shine(0.45).frame(width: size.width * 0.18, height: size.height * 0.12)
                        .position(x: size.width * 0.72, y: size.height * 0.78)
                }
                .clipShape(shape)
            }
    }

    private func shine(_ strength: Double) -> some View {
        Ellipse().fill(
            EllipticalGradient(colors: [.white.opacity(strength), .white.opacity(0)], center: .center))
    }
}

private struct SprayWay {
    let from: CGSize, to: CGSize
    var size = 1.0
}

/// Small pieces that fly out once and are gone.
private struct Spray<Piece: View>: View {
    let ways: [SprayWay]
    let seconds: Double
    @ViewBuilder let piece: Piece
    @State private var isOut = false

    var body: some View {
        ZStack {
            ForEach(ways.indices, id: \.self) { index in
                piece.scaleEffect(isOut ? 0.1 : ways[index].size)
                    .opacity(isOut ? 0 : 1)
                    .offset(isOut ? ways[index].to : ways[index].from)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: seconds)) { isOut = true } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
