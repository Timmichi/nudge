import Foundation
import Testing

@testable import Nudge

/// The move warning under the day picker (specs/006-nudges "A bubble reads", copy approved 2026-12-13). Expected words
/// are the spec's worked examples: Noah due Fri Dec 11 with Sat Dec 12 picked, and overdue on Sat Dec 5 with Sat Dec 12
/// the last day that covers and Sun Dec 13 picked.
@MainActor struct MoveWarningTests {
    private func noah(dueOn: String?, overdue: Bool = false, state: String = "open") -> PromiseItem.Friend {
        PromiseItem.Friend(
            id: "noah", shortName: "Noah", contactId: nil, state: state, rhythmDueOn: dueOn, rhythmOverdue: overdue)
    }

    // Break: the warning shown for a day that still keeps the rhythm, or its words or dates wrong.
    @Test func afterTheDueDaySaysWhenNoahWillShowAsDue() {
        let friends = [noah(dueOn: "2026-12-11")]
        #expect(MoveWarning.of(friends, picked: "2026-12-11", today: "2026-12-08") == nil)
        #expect(
            MoveWarning.of(friends, picked: "2026-12-12", today: "2026-12-08")
                == MoveWarning(
                    title: "Saturday is after Noah's due day",
                    detail: "To keep your rhythm with Noah, pick Fri Dec 11 or earlier. Saturday still works, but Noah "
                        + "will show as due on Friday."))
    }

    // Break: "due on Friday" said on the due day itself.
    @Test func onTheDueDayItSaysToday() {
        let warning = MoveWarning.of([noah(dueOn: "2026-12-11")], picked: "2026-12-12", today: "2026-12-11")
        #expect(warning?.detail?.hasSuffix("but Noah will show as due today.") == true)
    }

    // Break: the before-the-due-day words used once overdue, or the day the nudge stays until isn't picked minus 7.
    @Test func overdueSaysUntilWhenTheNudgeStays() {
        let friends = [noah(dueOn: "2026-12-12", overdue: true)]
        #expect(
            MoveWarning.of(friends, picked: "2026-12-13", today: "2026-12-05")
                == MoveWarning(
                    title: "Sunday is too late to catch up with Noah",
                    detail: "You're overdue with Noah, so pick Sat Dec 12 or earlier to get back on track. Sunday "
                        + "still works, but Noah's nudge stays on Today until Sun Dec 6."))
    }

    // Break: a warning for a friend this promise doesn't alone keep (no due day sent) or who cancelled.
    @Test func noWarningWithoutADueDayOrForACancelledFriend() {
        #expect(MoveWarning.of([noah(dueOn: nil)], picked: "2027-01-30", today: "2026-12-08") == nil)
        let cancelled = noah(dueOn: "2026-12-11", state: "friend_cancelled")
        #expect(MoveWarning.of([cancelled], picked: "2026-12-30", today: "2026-12-08") == nil)
    }
}
