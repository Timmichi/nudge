import SwiftUI
import UIKit

/// A drag on a row of a scrolling list that only begins when it sets off sideways. One that sets off up or down scrolls
/// the list, wherever on the row it starts.
struct SidewaysDrag: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let onBegan: () -> Void
    /// How far across the finger is from where it went down.
    let onMoved: (CGFloat) -> Void
    let onEnded: () -> Void
    /// iOS took the drag away (the menu, a call).
    let onCancelled: () -> Void

    static func setsOffSideways(_ moved: CGPoint) -> Bool { abs(moved.x) > 1.2 * abs(moved.y) }

    /// Follows the finger itself, its lift too. On a busy phone UIKit can begin and end a pan with nothing in between,
    /// and the pan's own `translation` is then 0 for a whole swipe.
    final class Pan: UIPanGestureRecognizer {
        private var finger: UITouch?
        private var start = CGPoint.zero
        /// From where the finger went down to where it is.
        private(set) var moved = CGPoint.zero

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if finger == nil, let touch = touches.first {
                finger = touch
                start = touch.location(in: nil)
                moved = .zero
            }
            super.touchesBegan(touches, with: event)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            follow(touches)
            super.touchesMoved(touches, with: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            follow(touches)
            super.touchesEnded(touches, with: event)
        }

        override func reset() {
            super.reset()
            finger = nil
        }

        private func follow(_ touches: Set<UITouch>) {
            guard let finger, touches.contains(finger) else { return }
            let now = finger.location(in: nil)
            moved = CGPoint(x: now.x - start.x, y: now.y - start.y)
        }
    }

    final class Gate: NSObject, UIGestureRecognizerDelegate {
        /// By how far it has moved: a slow drag's speed is still 0 as it sets off.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? Pan else { return true }
            return SidewaysDrag.setsOffSideways(pan.moved)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Gate { Gate() }

    func makeUIGestureRecognizer(context: Context) -> Pan {
        let pan = Pan()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: Pan, context: Context) { pan.isEnabled = enabled }

    func handleUIGestureRecognizerAction(_ pan: Pan, context: Context) {
        switch pan.state {
        case .began:
            onBegan()
            onMoved(pan.moved.x)
        case .changed: onMoved(pan.moved.x)
        case .ended:
            onMoved(pan.moved.x)
            onEnded()
        case .cancelled: onCancelled()
        default: break
        }
    }
}
