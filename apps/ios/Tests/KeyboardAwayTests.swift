import Testing
import UIKit

@testable import NudgeUI

/// Which drags put a sheet's keyboard away (`specs/013-edit-in-place`, rule 6).
@MainActor
struct KeyboardAwayTests {
    /// Break: a sideways swipe that drifts down putting the keyboard away (Tim, 2026-12-23), or a thumb's slightly slanted
    /// drag down no longer doing it.
    @Test func onlyADragThatSetsOffDownwardCounts() {
        typealias Catcher = KeyboardAwayGestures.Catcher
        #expect(Catcher.setsOffDown(CGPoint(x: 0, y: 300)))
        #expect(Catcher.setsOffDown(CGPoint(x: -120, y: 300)))
        #expect(Catcher.setsOffDown(CGPoint(x: 240, y: 300)))
        #expect(!Catcher.setsOffDown(CGPoint(x: 300, y: 120)))
        #expect(!Catcher.setsOffDown(CGPoint(x: -300, y: 310)))
        #expect(!Catcher.setsOffDown(CGPoint(x: 0, y: -300)))
    }

    /// Break: the sheet's drag no longer asking which way it set off.
    @Test func theSheetsDragAsksWhichWayItSetOff() {
        let catcher = KeyboardAwayGestures.Catcher()
        let drag = MovingDrag()
        catcher.drag = drag
        drag.speed = CGPoint(x: 300, y: 120)
        #expect(!catcher.gestureRecognizerShouldBegin(drag))
        drag.speed = CGPoint(x: 0, y: 300)
        #expect(catcher.gestureRecognizerShouldBegin(drag))
    }
}

private final class MovingDrag: UIPanGestureRecognizer {
    var speed = CGPoint.zero
    override func velocity(in view: UIView?) -> CGPoint { speed }
}
