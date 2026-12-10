import NudgeUI
import Testing

/// The What field (spec F4: at most 40 characters counted as a person would, a counter from 30, a one-tap "Remove the
/// name" when a friend on the chip is named in it).
struct WhatFieldTests {
    /// Break: counting UTF-16 units (`utf16.count`) makes a skin-toned thumbs-up four characters, not one; dropping the
    /// code-point cap lets 40 families (280 code points) through, which the server refuses (apps/api/src/rules/title.ts).
    @Test func charactersAreCountedAsAPersonWould() {
        #expect(WhatField.counter(for: String(repeating: "a", count: 29)) == nil)
        #expect(WhatField.counter(for: "Basketball at the park after wo") == "9 left")
        #expect(WhatField.counter(for: String(repeating: "👍🏽", count: 30)) == "10 left")
        #expect(WhatField.fitted(String(repeating: "👍🏽", count: 41)) == String(repeating: "👍🏽", count: 40))
        // The server's other cap: at most 160 code points. A family is 7, so 22 of them (154) fit and a 23rd doesn't.
        #expect(WhatField.fitted(String(repeating: "👨‍👩‍👧‍👦", count: 40)) == String(repeating: "👨‍👩‍👧‍👦", count: 22))
    }

    /// Break: matching the name anywhere in a word finds Sam in "Samantha"; matching with capitals misses "sam".
    @Test func aNameIsFoundAsAWholeWordIgnoringCapitals() {
        #expect(WhatField.namesFound(in: "basketball with sam", names: ["Sam"]))
        #expect(!WhatField.namesFound(in: "Samantha's party", names: ["Sam"]))
        #expect(!WhatField.namesFound(in: "Go for a run", names: []))
    }

    /// Worked examples: the chip already says who, so the words keep only what to do. Break: leaving the "with" before
    /// the name gives "Basketball with"; removing only the first name leaves "& Priya"; matching only a name's first
    /// word, or "Mary" before "Mary Jane", leaves "Lunch Jane"; taking "Sam's" alone leaves "Dinner at".
    @Test func removingTheNameKeepsWhatToDo() {
        #expect(WhatField.removingNames(["Sam"], from: "Basketball with Sam") == "Basketball")
        #expect(WhatField.removingNames(["Noah"], from: "Bring Noah some soup") == "Bring some soup")
        #expect(WhatField.removingNames(["Sam", "Priya"], from: "Lunch with Sam & Priya") == "Lunch")
        #expect(WhatField.removingNames(["Sam"], from: "Sam's birthday") == "Birthday")
        #expect(WhatField.removingNames(["Sam"], from: "Samantha's party") == "Samantha's party")
        #expect(WhatField.removingNames(["Sam"], from: "Pick up a gift from Sam") == "Pick up a gift")
        #expect(WhatField.removingNames(["Mary Jane"], from: "Lunch with Mary Jane") == "Lunch")
        #expect(WhatField.removingNames(["Mary", "Mary Jane"], from: "Lunch with Mary Jane") == "Lunch")
        #expect(WhatField.removingNames(["Sam"], from: "Dinner at Sam's") == "Dinner")
    }
}
