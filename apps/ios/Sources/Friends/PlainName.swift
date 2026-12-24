/// A friend's name as said in a sentence (docs/copy.md, "Names in sentences"): the saved name without emoji or
/// decorative symbols, so a friend saved as "Ingrid ❤️" reads "Take a break from Ingrid?". Labels (the page title, list
/// rows, chips, faces) keep the name as saved. A name that is only emoji ("🐶") stays as saved. Tim, 2026-12-20.
/// The server's `plainName` (apps/api/src/rules/friend-names.ts) follows the same rule.
func plainName(_ saved: String) -> String {
    let kept = saved.filter { !isDecoration($0) }
    let words = kept.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return words.contains { $0.isLetter || $0.isNumber } ? words : saved
}

/// An emoji (with its skin tone, flag letters, keycap or joined family) or a symbol like ♡ or ★. A plain digit or "#"
/// is kept: they count as emoji in Unicode only when a keycap or emoji style follows.
private func isDecoration(_ letter: Character) -> Bool {
    letter.unicodeScalars.contains { scalar in
        let value = scalar.value
        return scalar.properties.isEmojiPresentation || scalar.properties.isEmojiModifier
            || scalar.properties.generalCategory == .otherSymbol
            // Emoji style, the keycap mark, flag letters, and the tags in flags like England's. Not the joiner: a family's
            // has its people with it, and Sinhala and Malayalam join letters with it ("ශ්‍රී"; from /code-review).
            || value == 0xFE0F || value == 0x20E3 || (0x1F1E6...0x1F1FF).contains(value)
            || (0xE0020...0xE007F).contains(value)
    }
}
