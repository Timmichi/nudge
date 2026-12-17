import NudgeUI
import Testing

@testable import Nudge

/// The guess under Counts as (`specs/014-quick-promise`, point 8), from Tim's example and the spec's.
struct KindWordsTests {
    // Tim, 2026-12-16: "Give him a christmas gift" counting as Text should say it sounds like a Give. Break: the gift
    // missed, or the line guessing Text from nothing.
    @Test(arguments: [
        ("Give him a christmas gift", CountsAs.give), ("Text Sam happy birthday", .text), ("Call mom", .call),
        ("Dinner at Bestia", .meetUp), ("Basketball at the park", .play), ("Help Leo move", .help),
        ("FaceTime Priya!", .call),
    ])
    func wordsThatPointToOneKind(_ words: String, _ kind: CountsAs) {
        #expect(KindWords.guess(words) == kind)
    }

    // Spec 8: only a confident guess shows. Break: a line shown for words that point two ways, or for none, or for
    // a word found inside another ("calling" isn't "call", "gifted" isn't "gift").
    @Test(arguments: ["Call Sam about dinner", "Gym", "", "Jeun", "recalled", "Get her a ring"])
    func noGuessWhenUnsure(_ words: String) {
        #expect(KindWords.guess(words) == nil)
    }

    @Test func theLineSaysWhatItSoundsLike() {
        #expect(KindWords.soundsLike(.give) == "Sounds like a gift")
    }
}
