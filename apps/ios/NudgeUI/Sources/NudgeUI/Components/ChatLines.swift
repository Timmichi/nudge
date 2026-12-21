import SwiftUI

/// What you sent to Nudge, on the right in a navy bubble (frames `Tell/review` and `Tell/one-thing`). When a message
/// changed a card already in the chat ("make it Sunday"), the change shows under it with Undo (spec 010, item 5).
public struct YouSaid: View {
    let text: String
    let change: ChangeLine?

    public init(_ text: String, change: ChangeLine? = nil) {
        self.text = text
        self.change = change
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: NudgeSpace.xs) {
            Text(text).font(NudgeFont.text).foregroundStyle(NudgeColor.onFill)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
                .background(NudgeColor.toast, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
                .accessibilityLabel("You said: \(text)")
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

/// Nudge's line in the chat, on the left beside its mark ("Here's a plan for Noah."), with the AI tag every line from
/// the model carries (spec 010, decision 8). Nudge's fixed lines (off topic, can't help, paused) use it too, without the
/// tag: the app wrote them, not the model.
///
/// When its card is missing something worth adding, the app puts one offer after the tag, as a link: "Add a time?"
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

    let line: String
    let fromAI: Bool
    let offer: Offer?
    let notes: [String]

    /// - Parameters:
    ///   - fromAI: the model wrote the line: it shows the AI tag.
    ///   - offer: the app's one offer after the line; nil for none.
    ///   - notes: the days of the notes a talk reply used ("Mon, Dec 21"), as chips beside the AI tag under the words
    ///     (talk first, board `Chat/talk · talking it over`). Not tappable until the Notes tab opens a day's note.
    public init(_ line: String, fromAI: Bool = true, offer: Offer? = nil, notes: [String] = []) {
        self.line = line
        self.fromAI = fromAI
        self.offer = offer
        self.notes = notes
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NudgeSpace.s) {
            ChatMark()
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
            .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
            .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
            .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.cardEdge))
        }
        .padding(.trailing, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (fromAI ? "Nudge, written by AI: \(line)" : "Nudge: \(line)")
                + (notes.isEmpty ? "" : ". From your notes of \(notes.joined(separator: ", "))")
        )
        // The offer is the line's one action: VoiceOver lists it under Actions.
        .accessibilityActions {
            if let offer, !offer.done { Button(offer.words, action: offer.action) }
        }
    }

    @ViewBuilder private var said: some View {
        if notes.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                Text(line).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if fromAI { AITag() }
            }
        } else {
            // A reply from your notes: the tag and the notes' days in a row under the words.
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text(line).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if fromAI { AITag() }
                    ForEach(notes, id: \.self) { NoteDayChip(day: $0) }
                }
            }
        }
    }

    @ViewBuilder private var offerLink: some View {
        if let offer {
            Button(offer.words, action: offer.action).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                .buttonStyle(.plain).fixedSize()
                .opacity(offer.done ? 0 : 1).disabled(offer.done)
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

/// While Nudge works on an answer: its mark beside three dots that rise in turn (frame `Tell/sent`); still with Reduce
/// Motion. The mark's own cooking animation (010 I1, PR #464) replaces the dots once it's merged.
public struct NudgeCooking: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotionSetting
    /// Drawn still, for the gallery's and the snapshot's picture.
    private let still: Bool
    private var reduceMotion: Bool { still || reduceMotionSetting }

    public init() { still = false }

    init(still: Bool) { self.still = still }

    public var body: some View {
        HStack(alignment: .center, spacing: NudgeSpace.s) {
            ChatMark()
            TimelineView(.animation(paused: reduceMotion)) { context in
                let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        let lift = reduceMotion ? 0 : max(0, sin(time * 5 - Double(index) * 0.8))
                        Circle().fill(NudgeColor.inkSoft).frame(width: 7, height: 7)
                            .opacity(0.45 + 0.55 * lift).offset(y: -3 * lift)
                    }
                }
            }
            .padding(.horizontal, NudgeSpace.l).frame(height: 40)
            .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
            .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.cardEdge))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nudge is working on it")
    }
}

/// Nudge's mark beside its lines, the same size in each so they line up.
struct ChatMark: View {
    /// Its column's width, so what sits under a line (the who chips, the quick replies) lines up with the line.
    static let width: CGFloat = 24

    var body: some View {
        NudgeMark(size: 18).frame(width: Self.width, height: 40)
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
