import SwiftUI

/// The light formatting Nudge's replies use (spec 010, "How replies look"): paragraphs split by a blank line, `**bold**`,
/// and list items that start with "- ". Any other mark shows as it was written.
public enum ReplyFormat {
    /// A stretch of words, bold or not.
    public struct Run: Equatable, Sendable {
        public let text: String
        public let bold: Bool

        public init(text: String, bold: Bool) {
            self.text = text
            self.bold = bold
        }
    }

    public enum Block: Equatable, Sendable {
        case paragraph([Run])
        case item([Run])

        var runs: [Run] {
            switch self {
            case .paragraph(let runs), .item(let runs): runs
            }
        }
    }

    /// The reply as paragraphs and list items. Lines next to each other stay one paragraph, each on its own line.
    public static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(runs(paragraph.joined(separator: "\n")))) }
            paragraph = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                endParagraph()
            } else if trimmed.hasPrefix("- ") {
                endParagraph()
                blocks.append(.item(runs(String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces))))
            } else {
                paragraph.append(trimmed)
            }
        }
        endParagraph()
        return blocks
    }

    /// `**` around words makes them bold; one left unpaired shows as written.
    public static func runs(_ line: String) -> [Run] {
        var parts = line.components(separatedBy: "**")
        // An even count of parts means an odd count of marks: the last one has no pair.
        if parts.count.isMultiple(of: 2), let last = parts.popLast(), let before = parts.popLast() {
            parts.append(before + "**" + last)
        }
        return parts.enumerated().compactMap { index, part in
            part.isEmpty ? nil : Run(text: part, bold: !index.isMultiple(of: 2))
        }
    }

    /// The reply's words without the marks, as Copy and VoiceOver give them: a blank line between paragraphs, each list
    /// item on its own line.
    /// A list item's bold lead and the words under it, on their own lines; nil when it has no bold lead with words
    /// after it. Punctuation right after the lead stays on its line ("**Ramen on 24th**: You wrote…" shows "Ramen on
    /// 24th:", then "You wrote…"), never starting the next one (from /code-review).
    public static func leadLine(_ runs: [Run]) -> (lead: [Run], rest: [Run])? {
        guard let lead = runs.first, lead.bold, runs.count > 1 else { return nil }
        var rest = Array(runs.dropFirst())
        let next = rest[0]
        let stuck = next.text.prefix { !$0.isWhitespace }
        guard !stuck.isEmpty else { return ([lead], rest) }
        rest[0] = Run(text: String(next.text.dropFirst(stuck.count)), bold: next.bold)
        if rest[0].text.allSatisfy(\.isWhitespace) { rest.removeFirst() }
        return rest.isEmpty ? nil : ([lead, Run(text: String(stuck), bold: next.bold)], rest)
    }

    public static func plain(_ text: String) -> String {
        var plain = ""
        var lastWasItem = false
        for block in blocks(text) {
            let words = block.runs.map(\.text).joined()
            let isItem = { if case .item = block { true } else { false } }()
            if !plain.isEmpty { plain += isItem && lastWasItem ? "\n" : "\n\n" }
            plain += isItem ? "• " + words : words
            lastWasItem = isItem
        }
        return plain
    }

    /// How many words the reply has, as `ReplyText` counts them when it types them out.
    public static func wordCount(_ text: String) -> Int {
        blocks(text).reduce(0) { total, block in
            total + block.runs.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        }
    }
}

/// Nudge's reply as plain text across the sheet, with its light formatting (spec 010, "How replies look"): short
/// paragraphs, a bold lead-in, a short list whose bold lead sits on its own line. `shown` types it out: only the first
/// `shown` words show, the rest keep their place unseen, so the reply never grows or reflows as it's typed.
public struct ReplyText: View {
    let text: String
    let shown: Int?

    /// - Parameters:
    ///   - shown: how many words show while it's typed out; nil for all.
    public init(_ text: String, shown: Int? = nil) {
        self.text = text
        self.shown = shown
    }

    public var body: some View {
        let blocks = ReplyFormat.blocks(text)
        let starts = Self.firstWords(blocks)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .paragraph(let runs):
                    Text(styled(runs, from: starts[index]))
                case .item(let runs):
                    HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                        Text("•").foregroundStyle(revealed(starts[index]) ? NudgeColor.ink : .clear)
                        item(runs, from: starts[index])
                    }
                    .padding(.leading, NudgeSpace.xs)
                }
            }
        }
        .font(NudgeFont.reply).foregroundStyle(NudgeColor.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ReplyFormat.plain(text))
    }

    /// A list item: its bold lead on its own line, then the rest under it, as the board draws them.
    @ViewBuilder private func item(_ runs: [ReplyFormat.Run], from first: Int) -> some View {
        if let (lead, rest) = ReplyFormat.leadLine(runs) {
            VStack(alignment: .leading, spacing: 2) {
                Text(styled(lead, from: first))
                Text(styled(rest, from: first + lead.reduce(0) { $0 + Self.count($1.text) }))
                    .lineSpacing(2)
            }
        } else {
            Text(styled(runs, from: first))
        }
    }

    /// The runs as one text, word `from` onward counted in, each word past `shown` drawn clear.
    private func styled(_ runs: [ReplyFormat.Run], from first: Int) -> AttributedString {
        var result = AttributedString()
        var word = first
        for run in runs {
            // A bold lead or the words under it start their own line: no space in front.
            let text = result.characters.isEmpty ? run.text.trimmingLeading() : run.text
            for piece in Self.pieces(text) {
                var part = AttributedString(piece)
                if run.bold { part.font = NudgeFont.body(17, .bold, relativeTo: .body) }
                let isWord = !piece.allSatisfy(\.isWhitespace)
                if !revealed(word) { part.foregroundColor = .clear }
                if isWord { word += 1 }
                result += part
            }
        }
        return result
    }

    private func revealed(_ word: Int) -> Bool { shown.map { word < $0 } ?? true }

    /// The words and the spaces between them, in order.
    static func pieces(_ text: String) -> [String] {
        var pieces: [String] = []
        var current = ""
        for character in text {
            if let last = current.last, last.isWhitespace != character.isWhitespace {
                pieces.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    static func count(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    /// The number of the first word of each block.
    static func firstWords(_ blocks: [ReplyFormat.Block]) -> [Int] {
        var total = 0
        return blocks.map { block in
            defer { total += block.runs.reduce(0) { $0 + count($1.text) } }
            return total
        }
    }
}

extension String {
    fileprivate func trimmingLeading() -> String { String(drop(while: \.isWhitespace)) }
}

/// A reply's formatting, for previews, the gallery and the snapshot tests: the spec's example with paragraphs, a bold
/// lead-in list; a mark it doesn't use, shown as written; and the same reply halfway typed out.
public struct ReplyTextStates: View {
    public init() {}

    static let example = """
        That's a big move. March is about 10 weeks away, so there's time to plan something good.

        Two ideas from your notes:
        - **Ramen on 24th** You wrote on Nov 28 that Noah keeps asking to go back.
        - **A day at Point Reyes**: Noah said in October that he's never seen the lighthouse.

        Want to plan one of these?
        """

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xl) {
            ReplyText(Self.example)
            ReplyText("**Noah's** birthday is the 14th. # not a heading, and 5 ** 3 stays as written.")
            ReplyText(Self.example, shown: 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Reply text") {
    ScrollView { ReplyTextStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.paper)
}
