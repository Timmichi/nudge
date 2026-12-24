import Foundation
import NudgeUI

/// When a drag down puts the chat's keyboard away (spec 010, "Dragging the keyboard away"): once the chat is a little
/// under the highest the finger has taken it.
struct DragRule {
    /// The furthest the finger has the chat scrolled, while it holds it.
    private var furthest: CGFloat?

    mutating func held(_ held: Bool, at offset: CGFloat) { furthest = held ? offset : nil }

    /// Answers whether the keyboard goes. `fromBottom` is under 0 while the chat is pulled past its end: coming back
    /// from there is no drag down.
    mutating func moved(to offset: CGFloat, fromBottom: CGFloat) -> Bool {
        guard let before = furthest else { return false }
        let now = max(before, offset + min(0, fromBottom))
        furthest = now
        return offset < now - NudgeSpace.m
    }
}
