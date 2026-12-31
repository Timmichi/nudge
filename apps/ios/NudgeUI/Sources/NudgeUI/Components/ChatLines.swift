import SwiftUI

/// What you sent to Nudge, on the right in a soft bubble (board "Exploring · chat that feels like an agent", frame 2). When
/// a message changed a card already in the chat ("make it Sunday"), the change shows under it with Undo (spec 010, item
/// 5).
public struct YouSaid: View {
    let text: String
    let change: ChangeLine?
    let copy: (() -> Void)?
    @Environment(\.nudgeOnGlass) private var onGlass

    /// - Parameter copy: pressing and holding the bubble offers Copy; nil for no menu.
    public init(_ text: String, change: ChangeLine? = nil, copy: (() -> Void)? = nil) {
        self.text = text
        self.change = change
        self.copy = copy
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: NudgeSpace.xs) {
            Text(text).font(NudgeFont.reply).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
                .background(
                    onGlass ? NudgeColor.yourBubbleOnGlass : NudgeColor.yourBubble,
                    in: RoundedRectangle(cornerRadius: 22)
                )
                .accessibilityLabel("You said: \(text)")
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 22))
                .contextMenu { if let copy { Button("Copy", systemImage: "doc.on.doc", action: copy) } }
            change
        }
        // A short message hugs the right edge; a long one stops short of the left, so it still reads as yours.
        .padding(.leading, 48)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The one-line note under your words when they changed a card in place: what changed ("Moved to Sunday") and Undo,
/// which puts the card back as it was before that message (spec 010, item 5). Once undone it says so, quietly, and
/// offers nothing more.
public struct ChangeLine: View {
    let words: String
    let undone: Bool
    let undo: () -> Void

    /// - Parameters:
    ///   - words: what changed, as Nudge's app words it ("Moved to Sunday", "Added Sam").
    ///   - undone: Undo was tapped: "Undone" in place of the link.
    public init(_ words: String, undone: Bool = false, undo: @escaping () -> Void) {
        self.words = words
        self.undone = undone
        self.undo = undo
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.xs) {
            Image(systemName: "arrow.triangle.2.circlepath").font(NudgeFont.caption).accessibilityHidden(true)
            Text(words).strikethrough(undone)
            Text("·").accessibilityHidden(true)
            if undone {
                Text("Undone")
            } else {
                Button("Undo", action: undo).foregroundStyle(NudgeColor.ink)
                    .buttonStyle(.plain)
            }
        }
        .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Undo") { if !undone { undo() } }
    }
}

/// Nudge's line in the chat: plain text across the sheet, with no bubble and no mark (spec 010, "How replies look"),
/// and the AI tag every line from the model carries (decision 8). Nudge's fixed lines (off topic, can't help, paused)
/// use it too, without the tag: the app wrote them, not the model. A reply can carry light formatting (`ReplyText`).
///
/// Above it, what Nudge looked at (`LookedLine`). Under a talk reply, Copy and Retry beside the AI tag (`ReplyFooter`).
/// While it's typed out (`shown`), its AI tag, link and buttons wait until the words are done.
///
/// When its card is missing something worth adding, the app puts one offer after the line, as a link: "Add a time?"
/// (spec 010, "Changing a card by hand", "Helpful, not wordy"). The app writes it, not the model.
public struct NudgeSaid: View {
    /// A link after the line that opens what it offers.
    public struct Offer {
        let words: String
        let done: Bool
        let action: () -> Void

        /// - Parameters:
        ///   - words: what it offers, as a question ("Add a time?").
        ///   - done: what it offered is there now: the link goes but keeps its space, so nothing under the line moves
        ///     (from /code-review).
        public init(_ words: String, done: Bool = false, action: @escaping () -> Void) {
            self.words = words
            self.done = done
            self.action = action
        }
    }

    /// Copy and Retry under a talk reply.
    public struct Actions {
        let copy: () -> Void
        let retry: (() -> Void)?

        /// - Parameter retry: nil hides it (only the newest talk reply, while none of its cards is saved, has it).
        public init(copy: @escaping () -> Void, retry: (() -> Void)? = nil) {
            self.copy = copy
            self.retry = retry
        }
    }

    let line: String
    let fromAI: Bool
    let offer: Offer?
    let notes: [String]
    let looked: [LookedLine]
    let shown: Int?
    let actions: Actions?

    /// - Parameters:
    ///   - fromAI: the model wrote the line: it shows the AI tag.
    ///   - offer: the app's one offer after the line; nil for none.
    ///   - notes: the days of the notes a talk reply used ("Mon, Dec 21"), as chips beside the AI tag under the words
    ///     (talk first). Not tappable until the Notes tab opens a day's note.
    ///   - looked: what Nudge looked at, above the words.
    ///   - shown: while the reply is typed out, how many of its words show; nil once it's whole.
    ///   - actions: Copy and Retry under a talk reply; nil for none.
    public init(
        _ line: String, fromAI: Bool = true, offer: Offer? = nil, notes: [String] = [], looked: [LookedLine] = [],
        shown: Int? = nil, actions: Actions? = nil
    ) {
        self.line = line
        self.fromAI = fromAI
        self.offer = offer
        self.notes = notes
        self.looked = looked
        self.shown = shown
        self.actions = actions
    }

    /// The AI tag goes under the words, with what else is there, for a reply with Copy, note days or more than one
    /// paragraph; after the words for a one-line answer ("Here's a plan for Noah.").
    private var footed: Bool { actions != nil || !notes.isEmpty || ReplyFormat.blocks(line).count > 1 }
    private var typing: Bool { shown.map { $0 < ReplyFormat.wordCount(line) } ?? false }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            ForEach(Array(looked.enumerated()), id: \.offset) { $0.element }
            // The offer follows the line when it fits, else it goes under it.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                    said
                    offerLink
                }
                VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                    said
                    offerLink
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                (fromAI ? "Nudge, written by AI: \(ReplyFormat.plain(line))" : "Nudge: \(ReplyFormat.plain(line))")
                    + (notes.isEmpty ? "" : ". From your notes of \(notes.joined(separator: ", "))")
            )
            // The offer is the line's one action: VoiceOver lists it under Actions.
            .accessibilityActions {
                if let offer, !offer.done { Button(offer.words, action: offer.action) }
            }
            if footed, fromAI {
                Group {
                    if let actions {
                        ReplyFooter(notes: notes, copy: actions.copy, retry: actions.retry)
                    } else {
                        HStack(spacing: 6) {
                            AITag()
                            ForEach(notes, id: \.self) { NoteDayChip(day: $0) }
                        }
                    }
                }
                .opacity(typing ? 0 : 1)
            }
        }
        .padding(.trailing, NudgeSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var said: some View {
        if footed || !fromAI {
            ReplyText(line, shown: shown)
        } else {
            // After the words when they fit on one line, else under them.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                    ReplyText(line, shown: shown).fixedSize()
                    AITag().opacity(typing ? 0 : 1)
                }
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    ReplyText(line, shown: shown)
                    AITag().opacity(typing ? 0 : 1)
                }
            }
        }
    }

    @ViewBuilder private var offerLink: some View {
        if let offer {
            Button(offer.words, action: offer.action).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                .buttonStyle(.plain).fixedSize()
                .opacity(offer.done || typing ? 0 : 1).disabled(offer.done || typing)
        }
    }
}

/// "AI", small and quiet, on everything the model wrote: Nudge's lines and each card it proposes (spec 010, decision 8).
public struct AITag: View {
    public init() {}

    public var body: some View {
        Text("AI").font(NudgeFont.body(10, .heavy, relativeTo: .caption2)).tracking(0.6)
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(NudgeColor.chipEdge))
            .accessibilityLabel("Written by AI")
    }
}

/// While Nudge works on an answer: its mark breathes where the reply will go, small bubbles rising off it (spec 010, "While
/// Nudge works"; board frame 2). With Reduce Motion the mark fades slowly instead.
public struct NudgeCooking: View {
    /// Drawn still, for the gallery's and the snapshot's picture.
    private let still: Bool

    public init() { still = false }

    init(still: Bool) { self.still = still }

    public var body: some View {
        NudgeMark(size: 26, cooking: !still)
            .frame(width: 40, height: 40, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Nudge is working on it")
    }
}

/// What a new or empty chat offers to try (spec 010, item 11): three short examples, using your friends' names.
/// Tapping one fills the box; it doesn't send. They wrap onto a second line when they don't fit.
public struct SuggestionChips: View {
    let suggestions: [String]
    let pick: (String) -> Void

    public init(_ suggestions: [String], pick: @escaping (String) -> Void) {
        self.suggestions = suggestions
        self.pick = pick
    }

    public var body: some View {
        ChipFlow(spacing: NudgeSpace.s) {
            ForEach(suggestions, id: \.self) { words in
                Button {
                    pick(words)
                } label: {
                    Text(words).font(NudgeFont.body(14, .semibold, relativeTo: .subheadline))
                        .foregroundStyle(NudgeColor.ink)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(NudgeColor.paper, in: Capsule())
                        .overlay(Capsule().strokeBorder(NudgeColor.chipEdge))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Puts these words in the box")
            }
        }
    }
}

/// Every state of the chat's lines, for previews, the gallery and the snapshot tests.
public struct ChatLinesStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            SuggestionChips(["Dinner with Noah Friday at 7", "Remind me about Ana's birthday", "Ideas for Sam"]) { _ in
            }
            YouSaid("Dinner with Noah Fri 7, remind me at 6")
            NudgeSaid("Here's a plan for Noah.")
            // The card has no time: the app's one offer after the line.
            NudgeSaid("Here's a plan for Noah.", offer: .init("Add a time?") {})
            YouSaid("make it Sunday", change: ChangeLine("Moved to Sunday") {})
            YouSaid("add Sam", change: ChangeLine("Added Sam", undone: true) {})
            NudgeSaid(
                "I can't help with that one. You can still make it by hand with ＋ Promise or ＋ Reminder.", fromAI: false
            )
            NudgeCooking(still: true)
        }
    }
}

#Preview("Chat lines") {
    ScrollView { ChatLinesStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Chat lines, dark") {
    ScrollView { ChatLinesStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
