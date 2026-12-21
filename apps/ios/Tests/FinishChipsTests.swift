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
