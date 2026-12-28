import Testing

@testable import Nudge

/// "Call off this promise?" from its day on (specs/008-stars-streak): "Letting go of a missed promise puts it out", and
/// "Cancelled costs nothing". Both are said before you choose.
struct CallOffWordsTests {
    // Break: the flame not named, so it goes out by surprise; or a friend's cancelling not said to be free.
    @Test func sayWhatItCostsAndThatAFriendCancellingIsFree() {
        #expect(
            CantMakeItSheet.message(flame: 22, friends: ["Mom"])
                == "This puts out your 22-day flame, and Mom shows Drifting. If Mom cancelled, it costs nothing.")
        #expect(
            CantMakeItSheet.message(flame: 1, friends: ["Sam", "Priya", "Leo"])
                == "This puts out your 1-day flame, and Sam, Priya and Leo show Drifting. "
                + "If Sam, Priya or Leo cancelled, it costs nothing.")
        #expect(CantMakeItSheet.detail(flame: 22, friends: 1) == "Puts out your flame")
    }

    // Break: a flame that's already out said to go out.
    @Test func withNoFlameThereIsNoneToPutOut() {
        #expect(
            CantMakeItSheet.message(flame: 0, friends: ["Mom"])
                == "Mom shows Drifting until you catch up. If Mom cancelled, it costs nothing.")
        #expect(CantMakeItSheet.detail(flame: 0, friends: 1) == "Counts as a miss")
        // "After 6 days the miss is final": cancelling isn't an answer any more.
        #expect(
            CantMakeItSheet.message(flame: 0, friends: ["Mom"], canCancel: false)
                == "Mom shows Drifting until you catch up.")
    }

    // Break: yesterday's promise said to be for today.
    @Test func aLatePromiseSaysSo() {
        #expect(CantMakeItSheet.when("2026-12-31", today: "2026-12-31") == "Today")
        #expect(CantMakeItSheet.when("2026-12-30", today: "2026-12-31") == "1 day late")
    }
}
