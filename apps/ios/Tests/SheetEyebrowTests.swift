import Testing

@testable import Nudge

/// A sheet's top line is one line: its day goes in the part that always shows whole (Tim, 2026-12-14).
struct SheetEyebrowTests {
    // Break: the whole line passed as one, so a long name cuts "next due Dec 16" off.
    @Test func theRenewedLineKeepsItsDueDayWhole() {
        let friend = PromiseItem.Friend(id: "f", shortName: "Noah", contactId: nil, state: "open")
        let asked = StillWantNudge(
            bubbleId: "b", renewed: "Rhythm with Noah renewed · next due Dec 16", text: "Ask about the job",
            friend: friend)
        #expect(asked.eyebrow.words == "Rhythm with Noah renewed")
        #expect(asked.eyebrow.end == "· next due Dec 16")
        let plain = StillWantNudge(bubbleId: "b", renewed: "Rhythm renewed", text: "", friend: friend)
        #expect(plain.eyebrow.words == "Rhythm renewed")
        #expect(plain.eyebrow.end == nil)
    }
}
