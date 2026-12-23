/// A note is typed as one text, so Return, paste, selecting and deleting work across it as in any other. The server keeps
/// a line for each row, so Nudge can read them one by one.
enum NoteText {
    /// The lines `text` makes. A line whose words didn't change keeps its id, and its tags and dates with it. What was
    /// typed over takes the ids of the lines it replaced, in order.
    static func lines(_ text: String, from lines: [NotePageStore.Typed]) -> [NotePageStore.Typed] {
        let words = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let same = { (pair: (String, NotePageStore.Typed)) in pair.0 == pair.1.text }
        let above = zip(words, lines).prefix(while: same).count
        let below = zip(words.dropFirst(above).reversed(), lines.dropFirst(above).reversed()).prefix(while: same).count
        let replaced = Array(lines.dropFirst(above).dropLast(below))
        let changed = words.dropFirst(above).dropLast(below).enumerated().map { at, words in
            replaced.indices.contains(at)
                ? NotePageStore.Typed(id: replaced[at].id, text: words) : NotePageStore.Typed(text: words)
        }
        return lines.prefix(above) + changed + lines.suffix(below)
    }

    /// Lines from the server as they're shown: an empty one between each two, so they read as paragraphs.
    static func spaced(_ lines: [NotePageStore.Typed]) -> [NotePageStore.Typed] {
        guard !lines.isEmpty else { return [.init()] }
        return Array(lines.flatMap { [$0, .init()] }.dropLast())
    }
}
