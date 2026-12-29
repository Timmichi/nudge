import SwiftUI

/// Text that wraps between words and never inside one (Tim, 2026-12-28: a bubble split "Congratulate"). Offered less
/// width than its longest word, it takes that word's width. Only a word of more than `longest` letters may split, at a
/// syllable and with a hyphen, so one word can't make a bubble as wide as the screen.
struct WholeWords: View {
    private let text: String
    private let words: [Substring]

    /// "Congratulations" (15 letters) stays whole.
    private static let longest = 16

    init(_ text: String) {
        self.text = Self.hyphenated(text)
        words = self.text.split(whereSeparator: \.isWhitespace)
    }

    var body: some View {
        LongestWord {
            Text(text)
            // Never seen: they're there to be measured in the same font.
            ForEach(Array(words.enumerated()), id: \.offset) { Text($0.element).lineLimit(1).hidden() }
        }
    }

    /// The text with a soft hyphen (drawn only where a line ends) between the syllables of its very long words.
    static func hyphenated(_ text: String, locale: Locale = .current) -> String {
        var result = text
        let words: [Substring] = text.split(whereSeparator: \.isWhitespace)
        // From the end, so the places of the words before it still hold.
        for word in words.reversed() where word.count > longest {
            let string = String(word)
            var at = string.utf16.count
            var broken = string
            while true {
                at = CFStringGetHyphenationLocationBeforeIndex(
                    string as CFString, at, CFRange(location: 0, length: string.utf16.count), 0, locale as CFLocale, nil
                )
                guard at > 0 else { break }
                broken.insert("\u{AD}", at: String.Index(utf16Offset: at, in: broken))
            }
            result.replaceSubrange(word.startIndex..<word.endIndex, with: broken)
        }
        return result
    }
}

/// Lays out its first view at least as wide as the widest of the others, up to `most`.
private struct LongestWord: Layout {
    /// Room for 16 letters of a bubble's title at the largest text a bubble uses.
    private let most: CGFloat = 200

    private func offer(_ width: CGFloat?, _ subviews: Subviews) -> ProposedViewSize {
        guard let width else { return .unspecified }
        let word = subviews.dropFirst().map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return ProposedViewSize(width: max(width, min(word, most)), height: nil)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(offer(proposal.width, subviews)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: offer(proposal.width, subviews))
        for word in subviews.dropFirst() { word.place(at: bounds.origin, proposal: .unspecified) }
    }
}
