import NudgeUI
import Testing

/// Return in a field of one line, as a new promise's title, Day and Time read it (spec 014, point 5; from /code-review
/// on #506 and #507).
struct ReturnKeyTests {
    // Break: a paste with a line break in it counted as Return, moving the sheet on with mangled words.
    @Test func onlyOneNewLineAtTheEndIsReturn() {
        #expect(ReturnKey.pressed(old: "fri", new: "fri\n"))
        #expect(!ReturnKey.pressed(old: "", new: "Fri\n6pm"))
        #expect(!ReturnKey.pressed(old: "Sam", new: "Sam\nLunch\n"))
    }

    // Break: a paste on several lines run together ("Fri6pm") instead of keeping its first.
    @Test func aPasteOnSeveralLinesKeepsItsFirst() {
        #expect(ReturnKey.firstLine("Fri\n6pm") == "Fri")
        #expect(ReturnKey.firstLine("Dinner") == "Dinner")
    }
}
