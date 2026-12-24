import Testing

@testable import Nudge

/// Dragging the keyboard away from the chat (spec 010, "Dragging the keyboard away").
struct ChatDragTests {
    /// A drag up and then down in one go counts from where it turned. Break: the keyboard staying up through a long
    /// drag down, until the finger is under where it started (from /code-review).
    @Test func aDragThatTurnsCountsFromThere() {
        var drag = DragRule()
        drag.held(true, at: 500)
        let up = drag.moved(to: 700, fromBottom: 300)
        let few = drag.moved(to: 690, fromBottom: 310)
        let down = drag.moved(to: 680, fromBottom: 320)
        #expect(!up && !few && down)
    }

    /// A chat pulled up past its end and coming back is no drag down. Break: the keyboard going as a short chat springs
    /// back.
    @Test func comingBackFromPastTheEndKeepsIt() {
        var drag = DragRule()
        drag.held(true, at: 100)
        let past = drag.moved(to: 160, fromBottom: -60)
        let back = drag.moved(to: 100, fromBottom: 0)
        let down = drag.moved(to: 80, fromBottom: 20)
        #expect(!past && !back && down)
    }

    /// Only a finger puts it away. Break: the keyboard going as the chat scrolls by itself to what you sent.
    @Test func theChatMovingByItselfKeepsIt() {
        var drag = DragRule()
        drag.held(true, at: 500)
        drag.held(false, at: 500)
        let moved = drag.moved(to: 200, fromBottom: 300)
        #expect(!moved)
    }
}
