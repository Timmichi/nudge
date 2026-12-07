import NudgeUI
import SwiftUI
import Testing
import UIKit

/// A bubble's note under the title shows at most 2 lines (`Bubble.subline`), so a long note never makes the bubble
/// bigger. Break: taking `.lineLimit(2)` off the note lets a third line grow the circle.
@MainActor
struct BubbleViewTests {
    private func size(note: String) -> CGSize {
        let bubble = Bubble(
            id: "b", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", subline: note, stars: 20,
            person: .init(name: "Sam"))
        return UIHostingController(rootView: BubbleView(bubble))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
    }

    @Test func aNoteShowsAtMostTwoLines() {
        let threeLines = size(note: "Bring the jersey.\nMeet at the gym.\nCall before leaving.")
        let fourLines = size(note: "Bring the jersey.\nMeet at the gym.\nCall before leaving.\nTake the ball.")
        #expect(threeLines == fourLines)
    }
}
