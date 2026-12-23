import Testing

@testable import Nudge

/// Typed fields stop where the server does (zod's `.max`, a JavaScript string's length in UTF-16 units).
struct TypedLimitTests {
    // Break: counting characters as a person does, so 59 letters and an emoji (61 units) get through and the server
    // refuses the name.
    @Test func cutsByTheServersCountAtAWholeCharacter() {
        let letters = String(repeating: "a", count: 59)
        #expect(TypedLimit.name.fitted(letters + "👍") == letters)
        #expect(TypedLimit.name.fitted(letters + "b") == letters + "b")
        #expect(TypedLimit.details.fitted(String(repeating: "x", count: 2100)).utf16.count == 2000)
    }

    // Break: cutting the end of the whole text, so typing in the middle of a full field eats its last words.
    @Test func cutsWhatWasAddedNotTheEnd() {
        let full = String(repeating: "a", count: 56) + " end"
        #expect(TypedLimit.name.fitted("new " + full, from: full) == full)
        #expect(TypedLimit.name.fitted("Sam Joneson", from: "Sam Jones") == "Sam Joneson")
        let nearlyFull = String(repeating: "a", count: 54) + " end"
        #expect(TypedLimit.name.fitted("new " + nearlyFull, from: nearlyFull) == "ne" + nearlyFull)
    }

    // Break: the ✓ key adding a blank line once the note has a line break, or a paste with a break in it taken for the
    // key, which would glue its two lines together.
    @Test func tellsReturnFromAPaste() {
        #expect(TypedChange.withoutReturn(from: "Loves hiking", to: "Loves hiking\n") == "Loves hiking")
        #expect(TypedChange.withoutReturn(from: "One\nTwo", to: "One\nTwo\n") == "One\nTwo")
        #expect(TypedChange.withoutReturn(from: "One\n", to: "One\n\n") == "One\n")
        #expect(TypedChange.withoutReturn(from: "Call the dentsit", to: "Call the dentist\n") == "Call the dentist")
        #expect(TypedChange.withoutReturn(from: "Trip to Denver in May", to: "Call Priya\nBring ice") == nil)
        #expect(TypedChange.withoutReturn(from: "", to: "Buy milk\n") == nil)
    }

    // Break: the counter showing from the first letter, or never reaching 0.
    @Test func saysHowManyAreLeftOnceClose() {
        #expect(TypedLimit.name.left(String(repeating: "a", count: 49)) == nil)
        #expect(TypedLimit.name.left(String(repeating: "a", count: 50)) == 10)
        #expect(TypedLimit.name.left(String(repeating: "a", count: 60)) == 0)
    }
}
