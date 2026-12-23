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
        #expect(!Catcher.setsOffDown(CGPoint(x: 300, y: 120)))
        #expect(!Catcher.setsOffDown(CGPoint(x: -300, y: 310)))
        #expect(!Catcher.setsOffDown(CGPoint(x: 0, y: -300)))
    }
}
