import CoreGraphics
import Testing

@testable import Nudge

/// Five or more bubbles on Today's strip, as the board lays them out (spec F3).
@MainActor
struct BubbleMotionTests {
    private let zone = CGSize(width: 402, height: 400)

    /// Spec F3: the most important bubble takes the front (the strip's second place). Break: the strip keeping its old
    /// order when a refresh brings the same bubbles in a new order of importance, so the new top one stays off-screen.
    @Test func theSameBubblesInANewOrderPutTheMostImportantInFront() {
        let motion = BubbleMotion()
        motion.arrangeStrip(
            ["a", "b", "c", "d", "e", "f"], zone: zone, entry: .zero, floor: 400, fresh: true, teasing: false,
            inPlace: false)
        #expect(motion.strip?.order[1] == "a")
        // E became the most important (a promise moved to 6 PM today).
        motion.arrangeStrip(
            ["e", "a", "b", "c", "d", "f"], zone: zone, entry: .zero, floor: 400, fresh: false, teasing: false,
            inPlace: false)
        #expect(motion.strip?.order[1] == "e")
    }

    /// Break: a rescale (larger text, a new width) shuffling the strip: the very same list keeps its places.
    @Test func theVerySameListKeepsItsPlaces() {
        let motion = BubbleMotion()
        let ids = ["a", "b", "c", "d", "e", "f"]
        motion.arrangeStrip(ids, zone: zone, entry: .zero, floor: 400, fresh: true, teasing: false, inPlace: false)
        let before = motion.strip?.order
        motion.arrangeStrip(
            ids, zone: CGSize(width: 440, height: 380), entry: .zero, floor: 380, fresh: false, teasing: false,
            inPlace: false)
        #expect(motion.strip?.order == before)
    }
}
