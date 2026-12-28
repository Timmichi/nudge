import NudgeUI
import SwiftUI

/// A bubble sent to another day (a promise made for tomorrow from its question), floating from where it was on the board into that day's pill in the
/// strip, so it's clear it moved rather than went (Tim, 2026-12-22: "it should float off the screen to the right … this
/// bubble is just moving to another day"). It bows right before it rises, shrinks to a photo's size and fades as it
/// arrives, on `NudgeMotion.sent`; as it gets there `landed` pops the pill and puts the friend's photo in it.
struct SentFlight: View {
    let bubble: Bubble
    let from: SentBubble
    /// The middle of the pill, in `TodayView.space`.
    let to: CGPoint
    let landed: () -> Void

    @State private var progress: CGFloat = 0

    var body: some View {
        BubbleView(bubble)
            .modifier(
                FlightPath(
                    progress: progress, from: from.at, to: to, scale: from.scale,
                    endScale: NudgeMotion.sentSize / max(from.width, 1))
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { withAnimation(NudgeMotion.sent) { progress = 1 } }
            // On a clock rather than the animation's completion, which came half a second late on the simulator.
            .task {
                try? await Task.sleep(for: NudgeMotion.sentLands)
                landed()
            }
    }
}

/// The flight `progress` from 0 (where the bubble was) to 1 (in the pill): along a curve whose pull point is level with
/// the start and `NudgeMotion.sentBow` right of the further of the two ends, so it floats right before it rises; from
/// `scale` down to `endScale`; fading over the last part of the way.
private struct FlightPath: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    let from: CGPoint
    let to: CGPoint
    let scale: CGFloat
    let endScale: CGFloat

    /// Where it starts to fade, as a share of the way.
    private static let fadeFrom: CGFloat = 0.7

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        let pull = max(to.x, from.x) + NudgeMotion.sentBow
        let x = (1 - p) * (1 - p) * from.x + 2 * (1 - p) * p * pull + p * p * to.x
        let y = (1 - p) * (1 - p) * from.y + 2 * (1 - p) * p * from.y + p * p * to.y
        content
            .scaleEffect(scale + (endScale - scale) * p)
            .position(x: x, y: y)
            .opacity(p <= Self.fadeFrom ? 1 : (1 - p) / (1 - Self.fadeFrom))
    }
}
