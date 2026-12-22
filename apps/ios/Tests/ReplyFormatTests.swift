import NudgeUI
import Testing

/// Nudge's replies' light formatting (spec 010, "How replies look"): the model writes blank lines between paragraphs,
/// `**bold**` and "- " list items; the app shows those and any other mark as written.
struct ReplyFormatTests {
    /// The spec's example. Break: a list item read as a paragraph (its "- " showing), a bold lead lost, or two lines of
    /// one paragraph split into two.
    @Test func readsParagraphsBoldAndAList() {
        let reply = """
            That's a big move. March is about 10 weeks away.

            Two ideas from your notes:
            - **Ramen on 24th** You wrote on Nov 28 that Noah keeps asking to go back.
            - **A day at Point Reyes** Noah said in October that he's never seen the lighthouse.

            Want to plan one of these?
            """
        let blocks = ReplyFormat.blocks(reply)
        #expect(blocks.count == 5)
        #expect(
            blocks[2]
                == .item([
                    .init(text: "Ramen on 24th", bold: true),
                    .init(text: " You wrote on Nov 28 that Noah keeps asking to go back.", bold: false),
                ]))
        #expect(
            ReplyFormat.plain(reply) == """
                That's a big move. March is about 10 weeks away.

                Two ideas from your notes:

                • Ramen on 24th You wrote on Nov 28 that Noah keeps asking to go back.
                • A day at Point Reyes Noah said in October that he's never seen the lighthouse.

                Want to plan one of these?
                """)
    }

    /// Break: a lone "**" swallowing the rest of the reply into bold, or a heading or link mark hidden instead of shown
    /// as written.
    @Test func showsAnyOtherMarkAsWritten() {
        #expect(ReplyFormat.blocks("5 ** 3 is big") == [.paragraph([.init(text: "5 ** 3 is big", bold: false)])])
        #expect(ReplyFormat.plain("# Ideas\n[Ramen](https://x.y)") == "# Ideas\n[Ramen](https://x.y)")
    }

    /// The words the phone types out one by one: marks aren't words. Break: "**" or "-" counted, so the typing pauses on
    /// nothing, or a reply's last words never show.
    @Test func countsOnlyWords() {
        #expect(ReplyFormat.wordCount("Two ideas:\n- **Ramen** on 24th") == 5)
    }

    /// A bold lead with punctuation stuck to it keeps the punctuation on its line (from /code-review). Break: the words
    /// under it starting with ": ".
    @Test func punctuationStaysWithTheBoldLead() throws {
        let runs = ReplyFormat.runs("**Ramen on 24th**: You wrote on Nov 28.")
        let (lead, rest) = try #require(ReplyFormat.leadLine(runs))
        #expect(lead.map(\.text).joined() == "Ramen on 24th:")
        #expect(rest.map(\.text).joined() == " You wrote on Nov 28.")
        #expect(ReplyFormat.leadLine(ReplyFormat.runs("**Ramen**.")) == nil, "nothing under it: one line")
        #expect(ReplyFormat.leadLine(ReplyFormat.runs("**Ramen** on 24th"))?.lead.map(\.text) == ["Ramen"])
    }
}
