import SwiftUI
import Testing

@testable import NudgeUI

/// How tall the friend list on @ is (specs/015-notes, "Picking a friend with @"): the board's 370 by 246 for many, 118 for
/// two, with rows of 52.
struct MentionListTests {
    /// Break: whole rows only, so nothing says there are more friends; or empty glass under a short list.
    @Test(arguments: [(1, 66.0), (2, 118), (4, 222), (5, 246.2), (42, 246.2)])
    func boardHeights(friends: Int, height: Double) {
        #expect(abs(MentionList.height(friends: friends, row: 52, tallest: .infinity) - height) < 0.1)
    }

    /// Break: on a small phone, or with large text, the list runs under the top of the screen, or ends on a whole row.
    @Test(arguments: [(200.0, 194.2), (194, 142.2), (143, 142.2)])
    func littleRoom(room: Double, height: Double) {
        #expect(abs(MentionList.height(friends: 42, row: 52, tallest: room) - height) < 0.1)
        #expect(abs(MentionList.height(friends: 4, row: 52, tallest: room) - height) < 0.1)
    }

    /// Break: no friend to tap at all where there's hardly any room.
    @Test func alwaysOneFriend() {
        #expect(MentionList.height(friends: 42, row: 85, tallest: 60) > 85)
    }
}
