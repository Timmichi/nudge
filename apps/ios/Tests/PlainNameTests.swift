import Testing

@testable import Nudge

/// docs/copy.md, "Names in sentences" (Tim, 2026-12-20): a friend saved as "Rachel ❤️" is "Rachel" in a sentence.
struct PlainNameTests {
    // Tim's case and its kin. Break: the heart, a ball or a fire kept ("Take a break from Rachel ❤️?"), or a space
    // left over at either end.
    @Test func dropsEmojiAroundTheName() {
        #expect(plainName("Rachel ❤️") == "Rachel")
        #expect(plainName("❤️ Mom") == "Mom")
        #expect(plainName("Sam 🏀🔥") == "Sam")
        #expect(plainName("Bea ♡ ★") == "Bea")
        #expect(plainName("Jean ✨ Luc") == "Jean Luc")
    }

    // Emoji made of several parts. Break: a part left behind (a flag letter, the skin tone, the joiner in a family, or
    // the "1" of a keycap) shows as a stray box or digit after the name.
    @Test func dropsEmojiMadeOfParts() {
        #expect(plainName("Ana 🇵🇹") == "Ana")
        #expect(plainName("Ollie 🏴󠁧󠁢󠁥󠁮󠁧󠁿") == "Ollie")
        #expect(plainName("Jo 👍🏽") == "Jo")
        #expect(plainName("Mum 👨‍👩‍👧") == "Mum")
        #expect(plainName("Kai 1️⃣") == "Kai")
    }

    // Break: a name of only emoji turning into nothing ("Take a break from ?"), or real letters, accents, digits and
    // punctuation lost.
    @Test func keepsWhatIsAName() {
        #expect(plainName("🐶") == "🐶")
        for name in ["Zoë", "李明", "Jean-Luc", "Sam K.", "Agent 47", "Ke$$y", "#1 Fan", "ශ්\u{200D}රී"] {
            #expect(plainName(name) == name)
        }
    }
}
