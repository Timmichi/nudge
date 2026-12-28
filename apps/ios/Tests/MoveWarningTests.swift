import Foundation
import Testing

@testable import Nudge

/// The move warning under the day picker, in the words agreed on 2026-12-26: Noah is due Fri Dec 11, so he's late from
/// Saturday, the flame pauses on Saturday and Sunday, and it goes out on Mon Dec 14, the third late day.
@MainActor struct MoveWarningTests {
    private func noah(dueOn: String? = "2026-12-11", state: String = "open", name: String = "Noah")
        -> PromiseItem.Friend
    {
        PromiseItem.Friend(id: "noah", shortName: name, contactId: nil, state: state, rhythmDueOn: dueOn)
    }

    // Break: the warning shown for the due day itself, or the late days counted wrong.
    @Test func oneOrTwoDaysLateSaysTheFlamePauses() {
        #expect(MoveWarning.of([noah()], picked: "2026-12-11", flame: 22) == nil)
        #expect(
            MoveWarning.of([noah()], picked: "2026-12-12", flame: 22)
                == MoveWarning(
                    title: "Saturday is after Noah's due day",
                    detail: "Noah is due Fri Dec 11 and will be 1 day late by then. Your flame pauses until you catch "
                        + "up."))
        #expect(
            MoveWarning.of([noah()], picked: "2026-12-13", flame: 22)?.detail
                == "Noah is due Fri Dec 11 and will be 2 days late by then. Your flame pauses until you catch up.")
    }

    // Break: the flame said to pause when it's out by the day picked, or going out on the wrong day.
    @Test func threeOrMoreDaysLateSaysWhenTheFlameGoesOut() {
        let words = "Noah is due Fri Dec 11. Your flame goes out on Mon Dec 14 unless you catch up sooner."
        #expect(MoveWarning.of([noah()], picked: "2026-12-14", flame: 22)?.detail == words)
        #expect(
            MoveWarning.of([noah()], picked: "2026-12-15", flame: 1)
                == MoveWarning(title: "Tuesday is after Noah's due day", detail: words))
    }

    // Break: a flame that's already out said to pause or go out.
    @Test func withNoFlameItOnlySaysHowLate() {
        #expect(
            MoveWarning.of([noah()], picked: "2026-12-15", flame: 0)?.detail
                == "Noah is due Fri Dec 11 and will be 4 days late by then.")
    }

    // Break: a name's emoji read out in the sentence, or a long name cut.
    @Test func saysTheWholeNameWithoutItsEmoji() {
        let friend = noah(name: "Bartholomew Featherstonehaugh ❤️")
        #expect(
            MoveWarning.of([friend], picked: "2026-12-12", flame: 0)
                == MoveWarning(
                    title: "Saturday is after Bartholomew Featherstonehaugh's due day",
                    detail: "Bartholomew Featherstonehaugh is due Fri Dec 11 and will be 1 day late by then."))
    }

    // Break: the first friend on the promise named, and the flame said to go out days later than it does.
    @Test func withSeveralFriendsNamesTheOneDueFirst() {
        let sam = PromiseItem.Friend(
            id: "sam", shortName: "Sam", contactId: nil, state: "open", rhythmDueOn: "2026-12-10")
        #expect(
            MoveWarning.of([noah(dueOn: "2026-12-13"), sam], picked: "2026-12-14", flame: 22)
                == MoveWarning(
                    title: "Monday is after Sam's due day",
                    detail: "Sam is due Thu Dec 10. Your flame goes out on Sun Dec 13 unless you catch up sooner."))
    }

    // Break: a warning for a friend this promise doesn't alone keep (no due day sent) or who cancelled.
    @Test func noWarningWithoutADueDayOrForACancelledFriend() {
        #expect(MoveWarning.of([noah(dueOn: nil)], picked: "2027-01-30", flame: 22) == nil)
        #expect(MoveWarning.of([noah(state: "friend_cancelled")], picked: "2026-12-30", flame: 22) == nil)
    }
}
