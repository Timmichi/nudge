import SwiftUI

/// Show up now · Text's draft (board "Exploring · Text draft, Change it", DECIDED 2026-12-15; specs/007-hold-drop E):
/// the words drawn as the blue message bubble they become, the one exception to "blue is a nudge" (CLAUDE.md). Tapping
/// the bubble edits the words by hand. Above it, whom it's for and the changes left; under it, while Nudge rewrites,
/// the old words fade under "Making it warmer…" and can't be edited, and after a change "Made it warmer · Undo".
public struct TextDraft: View {
    /// What's under the words.
    public enum Status {
        /// Nothing: the words are yours to edit.
        case idle
        /// Nudge is writing ("Making it warmer…", "Writing a draft…"): the words fade and can't be edited.
        case writing(String)
        /// A change just landed ("Made it warmer"), with Undo.
        case changed(String, undo: () -> Void)
    }

    let label: String
    let changesLeft: String?
    @Binding var text: String
    let placeholder: String
    let status: Status
    let editing: FocusState<Bool>.Binding

    /// - Parameters:
    ///   - label: "Your text to Noah · tap to edit".
    ///   - changesLeft: "3 changes left", or none.
    ///   - placeholder: shown in an empty bubble ("Write your text").
    ///   - editing: the words' focus, so the screen knows when you type.
    public init(
        label: String, changesLeft: String?, text: Binding<String>, placeholder: String, status: Status,
        editing: FocusState<Bool>.Binding
    ) {
        self.label = label
        self.changesLeft = changesLeft
        _text = text
        self.placeholder = placeholder
        self.status = status
        self.editing = editing
    }

    private var isWriting: Bool {
        if case .writing = status { return true }
        return false
    }

    /// The bubble's shape: a message's, its tail corner bottom right.
    private static let shape = UnevenRoundedRectangle(
        topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20)

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Spacer(minLength: NudgeSpace.s)
                if let changesLeft {
                    Text(changesLeft).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            HStack {
                Spacer(minLength: 36)
                bubble
            }
            if case .changed(let words, let undo) = status {
                HStack(spacing: NudgeSpace.xs) {
                    Text(words).foregroundStyle(NudgeColor.inkSoft)
                    Text("·").foregroundStyle(NudgeColor.quiet)
                    // A 44 pt tap area that doesn't push the line away from the bubble.
                    Button("Undo", action: undo).fontWeight(.bold).foregroundStyle(NudgeColor.inkSoft)
                        .buttonStyle(.plain)
                        .padding(.vertical, NudgeSpace.m).padding(.horizontal, NudgeSpace.s)
                        .contentShape(Rectangle())
                        .padding(.vertical, -NudgeSpace.m).padding(.horizontal, -NudgeSpace.s)
                }
                .font(NudgeFont.pillDetail)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityElement(children: .contain)
            }
        }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            TextField(
                "", text: $text, prompt: Text(placeholder).foregroundStyle(NudgeColor.onFill.opacity(0.7)),
                axis: .vertical
            )
            .font(NudgeFont.text).foregroundStyle(NudgeColor.onFill).tint(NudgeColor.onFill)
            .lineSpacing(3)
            .focused(editing)
            .disabled(isWriting)
            .opacity(isWriting ? 0.45 : 1)
            .accessibilityLabel(label)
            if case .writing(let words) = status {
                Label(words, systemImage: "sparkles").font(NudgeFont.pillDetail.weight(.bold))
                    .foregroundStyle(NudgeColor.onFill)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(NudgeColor.draftBubble, in: Self.shape)
        .contentShape(Self.shape)
        .onTapGesture { if !isWriting { editing.wrappedValue = true } }
    }
}

/// Change it, under the draft (same board): Warmer · Shorter · More casual, and a field for anything else. While a
/// change is written, the one asked for shows checked and nothing else can be tapped; with no changes left, all of it
/// fades and one line says what's still possible.
public struct ChangeIt: View {
    let chips: [String]
    let asked: String?
    @Binding var words: String
    let noneLeft: String?
    let onChip: (String) -> Void
    let onSend: () -> Void

    /// - Parameters:
    ///   - chips: "Warmer", "Shorter", "More casual".
    ///   - asked: the chip being written now, or none.
    ///   - noneLeft: with no changes left, the line that says so; the chips and the field fade.
    public init(
        chips: [String], asked: String?, words: Binding<String>, noneLeft: String?,
        onChip: @escaping (String) -> Void, onSend: @escaping () -> Void
    ) {
        self.chips = chips
        self.asked = asked
        _words = words
        self.noneLeft = noneLeft
        self.onChip = onChip
        self.onSend = onSend
    }

    private var waiting: Bool { noneLeft != nil || asked != nil }
    private var hasWords: Bool { !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: NudgeSpace.s) {
                ForEach(chips, id: \.self) { chip in
                    // The chip being written stays as drawn (navy, checked), so it isn't disabled: the screen
                    // ignores a second tap on it.
                    ChoicePill(chip, selected: chip == asked, check: true, size: .compact) { onChip(chip) }
                        .disabled(waiting && chip != asked)
                        .opacity(waiting && chip != asked ? 0.5 : 1)
                }
            }
            HStack(spacing: NudgeSpace.s) {
                TextField("Or say what to change…", text: $words)
                    .font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                    .submitLabel(.send).onSubmit { if hasWords { onSend() } }
                if hasWords {
                    Button(action: onSend) {
                        Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(NudgeColor.onFill)
                            .frame(width: 36, height: 36).background(NudgeColor.maroonFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change it")
                }
            }
            .padding(.leading, NudgeSpace.l).padding(.trailing, 5)
            .frame(minHeight: 46)
            .background(NudgeColor.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(NudgeColor.line))
            .opacity(waiting ? 0.5 : 1)
            .disabled(waiting)
            if let noneLeft {
                Text(noneLeft).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The draft's states, for the previews and the Components gallery.
public struct TextDraftStates: View {
    @State private var draft = "Good luck Thursday! You've got this. Tell me how it goes 🤞"
    @State private var empty = ""
    @State private var words = ""
    @FocusState private var editing: Bool

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xl) {
            let label = "Your text to Noah · tap to edit"
            let chips = ["Warmer", "Shorter", "More casual"]
            VStack(spacing: NudgeSpace.m) {
                TextDraft(
                    label: label, changesLeft: "3 changes left", text: $draft, placeholder: "Write your text",
                    status: .idle, editing: $editing)
                ChangeIt(chips: chips, asked: nil, words: $words, noneLeft: nil, onChip: { _ in }, onSend: {})
            }
            VStack(spacing: NudgeSpace.m) {
                TextDraft(
                    label: label, changesLeft: "3 changes left", text: $draft, placeholder: "Write your text",
                    status: .writing("Making it warmer…"), editing: $editing)
                ChangeIt(chips: chips, asked: "Warmer", words: $words, noneLeft: nil, onChip: { _ in }, onSend: {})
            }
            TextDraft(
                label: label, changesLeft: "2 changes left", text: $draft, placeholder: "Write your text",
                status: .changed("Made it warmer", undo: {}), editing: $editing)
            VStack(spacing: NudgeSpace.m) {
                TextDraft(
                    label: label, changesLeft: "No changes left", text: $draft, placeholder: "Write your text",
                    status: .idle, editing: $editing)
                ChangeIt(
                    chips: chips, asked: nil, words: $words,
                    noneLeft: "That's all the changes for this text. Tap it to change the words yourself.",
                    onChip: { _ in }, onSend: {})
            }
            TextDraft(
                label: label, changesLeft: nil, text: $empty, placeholder: "Write your text", status: .idle,
                editing: $editing)
        }
    }
}

#Preview("Text draft") {
    ScrollView { TextDraftStates().padding(NudgeSpace.xxl) }.background(NudgeColor.background)
}

#Preview("Text draft · dark") {
    ScrollView { TextDraftStates().padding(NudgeSpace.xxl) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
