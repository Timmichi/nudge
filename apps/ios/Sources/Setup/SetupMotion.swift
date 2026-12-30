import NudgeUI
import SwiftUI

/// How long the setup's own small movements take, in seconds.
private enum SetupTime {
    /// New words wait for the old ones to go.
    static let wordsIn = 0.25, wordsOut = 0.15
}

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

extension AnyTransition {
    /// The old one is gone before the new one shows, so two sets of words never overlap.
    static var swapped: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: SetupTime.wordsIn).delay(SetupTime.wordsOut)),
            removal: .opacity.animation(.easeOut(duration: SetupTime.wordsOut)))
    }
}
