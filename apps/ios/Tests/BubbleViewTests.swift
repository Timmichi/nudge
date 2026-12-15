import NudgeUI
import SwiftUI
import Testing
import UIKit

/// A bubble's note under the title shows at most 2 lines (`Bubble.subline`), so a long note never makes the bubble
/// bigger. Break: taking `.lineLimit(2)` off the note lets a third line grow the circle; `.lineLimit(1)` hides the
/// second line.
@MainActor
struct BubbleViewTests {
    private func size(note: String? = "Go", stars: Int = 20) -> CGSize {
        let bubble = Bubble(
            id: "b", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", subline: note, stars: stars,
            person: .init(name: "Sam"))
        return UIHostingController(rootView: BubbleView(bubble))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
    }

    @Test func aNoteShowsAtMostTwoLines() {
        // Short lines, so a "…" never widens the bubble: only the number of lines shown changes its size.
        let oneLine = size(note: "Go")
        let twoLines = size(note: "Go\nNow")
        let threeLines = size(note: "Go\nNow\nLater")
        let fourLines = size(note: "Go\nNow\nLater\nAgain")
        #expect(twoLines.height > oneLine.height)
        #expect(threeLines == fourLines)
    }

    /// A bubble that would add nothing shows no number at all, never "★ 0" (Tim, 2026-12-15). Break: showing the star
    /// row whatever the number makes the zero bubble as tall as one with stars.
    @Test func noStarsShowsNoNumber() {
        #expect(size(stars: 0).height < size(stars: 20).height)
        #expect(size(stars: 10).height == size(stars: 20).height)
    }
}
