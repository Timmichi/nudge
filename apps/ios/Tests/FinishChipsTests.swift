import Testing

@testable import NudgeUI

/// What VoiceOver says for the chips after a check-in (specs/008-stars-streak, "Finishing the check-in").
@MainActor struct FinishChipsTests {
    // Break: the streak dropped from what's read, so a VoiceOver user hears "Monday cleared" with no number.
    @Test func theDarkChipSaysTheStreak() {
        #expect(Toast("Monday cleared", streak: 42).spoken == "Monday cleared, 42 day streak")
    }

    // Break: the rows kept in the order given, so a friend who went down is read (and drawn) before one who went up.
    @Test func upComesFirst() {
        let chip = PipChanges([
            .init(id: "n", name: "Noah", from: 3, to: 2), .init(id: "p", name: "Priya", from: 3, to: 4),
        ])
        #expect(chip.spoken == "Priya, up to 4 of 5 pips. Noah, down to 2 of 5 pips.")
    }
}

/// The milestone screen's days (spec F7: "only when the flame changes colour, at 7, 30, 100 and 365 days"). Break: a
/// full screen on an ordinary day, or none on day 7.
@Test func theMilestonesAreTheFlamesColourDays() {
    #expect([6, 7, 8, 29, 30, 31, 99, 100, 364, 365, 366].filter(StreakMilestone.at) == [7, 30, 100, 365])
}
