import NudgeUI
import Testing

/// The chat card's own small rules (spec 010, "Changing a card by hand").
struct ChatCardRulesTests {
    /// Details that are only spaces or line breaks read "Add details", not a blank row with Change (from the Claude
    /// review on #569). Break: a card whose details are " " showing an empty Details row.
    @Test func blankDetailsAreNone() {
        #expect(!ChatPromiseFields.hasDetails(" \n "))
        #expect(!ChatPromiseFields.hasDetails(""))
        #expect(ChatPromiseFields.hasDetails("Bring the photos"))
    }
}
