import Testing

@testable import Nudge

/// A sheet's top line is one line: its day goes in the part that always shows whole (Tim, 2026-12-14).
struct SheetEyebrowTests {
    // Break: the whole line passed as one, so a long name cuts "next due Dec 16" off.
    @Test func theRenewedLineKeepsItsDueDayWhole() {
        let friend = PromiseItem.Friend(id: "f", shortName: "Noah", contactId: nil, state: "open")
        let asked = StillWantNudge(
            bubbleId: "b", renewed: "Caught up with Noah · next due Dec 16", text: "Ask about the job",
            friend: friend)
        #expect(asked.eyebrow.words == "Caught up with Noah")
        #expect(asked.eyebrow.end == "· next due Dec 16")
        // Two or more have no due day. Break: a due day shown for one of them.
        let both = [("n", "Noah"), ("s", "Sam 🏀")].map {
            PromiseCalls.Renewed(friendId: $0.0, name: $0.1, nextDueOn: "2026-12-16")
        }
        #expect(TodayStore.renewedWords(both) == "Caught up with Noah & Sam")
        let plain = StillWantNudge(bubbleId: "b", renewed: "Rhythm renewed", text: "", friend: friend)
        #expect(plain.eyebrow.words == "Rhythm renewed")
        #expect(plain.eyebrow.end == nil)
    }
}
