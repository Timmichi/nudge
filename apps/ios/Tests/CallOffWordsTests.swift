import Testing

@testable import Nudge

/// The words on "Call off this promise?" (spec F4 "Editing", Tim 2026-12-14): both outcomes in one line, so the
/// bordered "Noah cancelled" reads as the free way out. Expected words are the spec's.
struct CallOffWordsTests {
    // Break: the second sentence dropped, so nothing says a friend's cancelling is free; or it shown on a promise to
    // yourself, which has no one to cancel.
    @Test func sayBothOutcomesAndOnlyNameFriendsWhoCanCancel() {
        #expect(
            CantMakeItSheet.message(friends: ["Noah"])
                == "It's today, so calling it off counts as broken. If Noah cancelled, it doesn't.")
        #expect(
            CantMakeItSheet.message(friends: ["Sam", "Priya", "Leo"])
                == "It's today, so calling it off counts as broken. If Sam, Priya or Leo cancelled, it doesn't.")
        #expect(CantMakeItSheet.message(friends: []) == "It's today, so calling it off counts as broken.")
    }
}
