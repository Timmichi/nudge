import Testing

@testable import Nudge

/// What the list says about days and words.
@MainActor struct NoteWordsTests {
    // Break: another year's note reading as this year's, or today's as a date.
    @Test func aDaysLabel() {
        #expect(NoteDays.label("2026-12-21", today: "2026-12-21") == "Today")
        #expect(NoteDays.label("2026-12-20", today: "2026-12-21") == "Sunday, Dec 20")
        #expect(NoteDays.label("2025-12-12", today: "2026-12-21") == "Friday, Dec 12, 2025")
    }

    // Break: "he" read as a name because Henry and Hector start with it ("Which he?"), or a word with no friends to
    // show read as a name. Spec 015: "Sam?" when two friends share the name, "Who?" for any other word.
    @Test func whoIsForAnyWordThatIsntAName() {
        #expect(NoteChips.isName("Sam", of: ["Sam Kim", "Sam Ortiz"]))
        #expect(!NoteChips.isName("he", of: ["Henry Park", "Hector Ruiz"]))
        #expect(!NoteChips.isName("She", of: ["Shelly Tran", "Sheila Moss"]))
        #expect(!NoteChips.isName("she", of: []))
    }
}
