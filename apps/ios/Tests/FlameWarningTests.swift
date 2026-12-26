import Testing

@testable import Nudge

/// What a break, no rhythm or removing a friend costs, said before you confirm (specs/003-friends, "It can't save the
/// flame"; board "Leo's page").
@MainActor struct FlameWarningTests {
    private func words(_ standing: FriendStanding?, days: Int = 22, name: String = "Leo") -> String? {
        let friend = FriendItem(
            id: "f1", name: name, firstName: name, middleName: nil, lastName: nil, contactId: nil, rhythmDays: 14,
            birthday: nil, pips: 3, onBreak: nil, status: "", standing: standing)
        return FlameWarning.words(for: friend, flame: FlameNow(days: days, today: "2026-12-30"))
    }

    // Break: the flame going out with no warning for someone late or due today, or its days missing.
    @Test func saysWhatItCostsWhenTheyreDueOrLate() {
        #expect(
            words(.init(tag: .drifting, daysLate: 1)) == "Leo is late, so this puts out your 22-day flame.")
        #expect(words(.init(tag: .due)) == "Leo is due today, so this puts out your 22-day flame.")
        #expect(
            words(.init(tag: .drifting, dueOn: "2026-12-30")) == "Leo is due today, so this puts out your 22-day flame."
        )
        #expect(words(.init(tag: .due), name: "Leo 🎸")?.hasPrefix("Leo is due") == true)
    }

    // "From a friend who isn't due, a break costs nothing." Break: warning about a flame that stays lit (caught up, or
    // drifting only because a promise was let go), or about one that's already out.
    @Test func saysNothingWhenItCostsNothing() {
        #expect(words(.init(tag: .caughtUp)) == nil)
        #expect(words(.init(tag: .drifting, dueOn: "2027-01-05")) == nil)
        #expect(words(.init(tag: .farAway, daysLate: 4), days: 0) == nil)
        #expect(words(nil) == nil)
    }
}
