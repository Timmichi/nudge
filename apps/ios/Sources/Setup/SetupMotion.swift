import NudgeUI
import SwiftUI

/// The slow bob Today's bubbles have. Still with Reduce Motion.
struct Floating: ViewModifier {
    var seconds = 2.2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let height = NudgeMotion.Bubbles.floatHeight
        content.phaseAnimator(reduceMotion ? [0] : [-height, height]) { view, y in
            view.offset(y: y)
        } animation: { _ in
            .easeInOut(duration: seconds)
        }
    }
}

/// A ring that keeps spreading from a bubble: this one is to be tapped.
struct TapRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            Circle().strokeBorder(NudgeColor.sparkle, lineWidth: 2)
                .phaseAnimator([false, true]) { ring, spread in
                    ring.scaleEffect(spread ? 1.16 : 1).opacity(spread ? 0 : 0.9)
                } animation: { spread in
                    spread ? .easeOut(duration: 1.6) : .linear(duration: 0.01)
                }
        }
    }
}

extension AnyTransition {
    /// The old one is gone before the new one shows, so two sets of words never overlap.
    static var swapped: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.15)),
            removal: .opacity.animation(.easeOut(duration: 0.15)))
    }

    /// A bubble fades in, and bursts as it goes.
    static var popped: AnyTransition {
        .asymmetric(
            insertion: .opacity,
            removal: .scale(scale: 1.2).combined(with: .opacity).animation(.easeOut(duration: 0.12)))
    }
}
