import NudgeUI
import Testing

/// The What field (spec F4: at most 40 characters counted as a person would, a counter from 30, a one-tap "Remove the
/// name" when a friend on the chip is named in it).
struct WhatFieldTests {
    /// Break: counting UTF-16 units (`utf16.count`) makes a skin-toned thumbs-up four characters, not one.
    @Test func charactersAreCountedAsAPersonWould() {
        #expect(WhatField.counter(for: String(repeating: "a", count: 29)) == nil)
        #expect(WhatField.counter(for: "Basketball at the park after wo") == "9 left")
        #expect(WhatField.counter(for: String(repeating: "👍🏽", count: 30)) == "10 left")
        #expect(WhatField.fitted(String(repeating: "👍🏽", count: 41)) == String(repeating: "👍🏽", count: 40))
    }

    /// Break: matching the name anywhere in a word finds Sam in "Samantha"; matching with capitals misses "sam".
    @Test func aNameIsFoundAsAWholeWordIgnoringCapitals() {
        #expect(WhatField.namesFound(in: "basketball with sam", names: ["Sam Lee"]))
        #expect(!WhatField.namesFound(in: "Samantha's party", names: ["Sam Lee"]))
        #expect(!WhatField.namesFound(in: "Go for a run", names: []))
    }

    /// Worked examples: the chip already says who, so the words keep only what to do. Break: leaving the "with" before
    /// the name gives "Basketball with"; removing only the first name leaves "& Priya".
    @Test func removingTheNameKeepsWhatToDo() {
        #expect(WhatField.removingNames(["Sam Lee"], from: "Basketball with Sam") == "Basketball")
        #expect(WhatField.removingNames(["Noah"], from: "Bring Noah some soup") == "Bring some soup")
        #expect(WhatField.removingNames(["Sam Lee", "Priya Shah"], from: "Lunch with Sam & Priya") == "Lunch")
        #expect(WhatField.removingNames(["Sam Lee"], from: "Sam's birthday") == "Birthday")
        #expect(WhatField.removingNames(["Sam Lee"], from: "Samantha's party") == "Samantha's party")
    }
}
