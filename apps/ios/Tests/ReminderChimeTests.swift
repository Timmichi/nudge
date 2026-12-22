import Foundation
import Testing

@testable import Nudge

/// Ticking reminders one after another climbs a scale, as in the motion prototype (`completeReminder`): each tick within
/// 4 seconds of the last goes one step up, in both the chime and the haptic; a longer pause starts again at the bottom.
/// Break: every tick playing the same note, the climb never starting again, or the steps running past the scale.
@MainActor
struct ReminderChimeTests {
    @Test func ticksInARowClimbAndAPauseStartsAgain() {
        let start = Date(timeIntervalSince1970: 1_000)
        var chime = ReminderChime()
        #expect(chime.ticked(at: start) == 0)
        #expect(chime.ticked(at: start + 1.5) == 1)
        #expect(chime.ticked(at: start + 3) == 2)
        // 4 seconds after the last one: the bottom of the scale again.
        #expect(chime.ticked(at: start + 7) == 0)
    }

    @Test func theScaleStopsAtItsTopNote() {
        let start = Date(timeIntervalSince1970: 1_000)
        var chime = ReminderChime()
        let steps = (0..<12).map { chime.ticked(at: start + Double($0)) }
        #expect(steps.last == 7, "The prototype's scale has 8 notes")
    }
}
