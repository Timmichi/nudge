import NudgeUI
import Testing

/// The small rules inside NudgeUI's chat card parts (spec 010, "Changing a card by hand").
struct ChatEditRulesTests {
    /// Return keeps the words only when ✓ would: on empty words it does nothing (from the Claude review on #566).
    /// Break: Return keeping a card with no words while ✓ is faded.
    @Test func returnOnEmptyWordsKeepsNothing() {
        let edited = ActionBox.Editing.typed("\n", returnKeeps: true, canKeep: false)
        #expect(edited.words == "")
        #expect(!edited.keeps)
    }

    /// Return keeps the words; a line break pasted in the middle is a space and keeps nothing. Break: "Dinner with
    /// Noah\nat Lucia's" saved as "Dinner with Noahat Lucia's" and the editor closing on a paste.
    @Test func aPastedLineBreakIsASpace() {
        #expect(ActionBox.Editing.typed("Dinner\n", returnKeeps: true, canKeep: true) == ("Dinner", true))
        let pasted = ActionBox.Editing.typed("Dinner with Noah\nat Lucia's", returnKeeps: true, canKeep: true)
        #expect(pasted.words == "Dinner with Noah at Lucia's")
        #expect(!pasted.keeps)
    }
}
