import SwiftUI
import UIKit

/// Hears every touch on a view and never takes one from what is under it. SwiftUI's own tap isn't told about a touch
/// that opens a system menu ("Counts as") or scrolls.
struct AnyTouch: UIGestureRecognizerRepresentable {
    let down: () -> Void
    /// The finger lifted, started a drag, or was taken over by iOS. A drag calls it again as it lifts: a button still
    /// under the finger acts then.
    let used: () -> Void

    final class Listener: UIGestureRecognizer {
        var down: () -> Void = {}
        var used: () -> Void = {}
        /// Where the finger went down; nil when none is.
        private var start: CGPoint?
        private var dragging = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard start == nil, let touch = touches.first else { return }
            start = touch.location(in: nil)
            down()
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard !dragging, let start, let now = touches.first?.location(in: nil),
                hypot(now.x - start.x, now.y - start.y) > 10
            else { return }
            dragging = true
            used()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
        /// A button or a scroll that takes the touch doesn't stop this from hearing the rest of it.
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        private func finish() {
            if start != nil { used() }
            start = nil
            dragging = false
            state = .failed
        }
    }

    func makeUIGestureRecognizer(context: Context) -> Listener {
        let listener = Listener()
        listener.cancelsTouchesInView = false
        listener.delaysTouchesEnded = false
        return listener
    }

    func updateUIGestureRecognizer(_ listener: Listener, context: Context) {
        listener.down = down
        listener.used = used
    }
}
