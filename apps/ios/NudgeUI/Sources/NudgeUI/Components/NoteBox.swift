import SwiftUI

/// The box at the top of Notes (spec 015, "One running list"; board "Notes as one list", 1 and 2, approved
/// 2026-12-22): one line asking what's new, with a mic. While it's written in it grows in place, with the friends and
/// days Nudge spots in the words under them, then the mic and Save.
public struct NoteBox: View {
    @Binding var text: String
    let prompt: String
    let open: Bool
    let typing: FocusState<Bool>.Binding
    let tags: [NoteTag]
    let dates: [NoteDate]
    let left: Int?
    let saving: Bool
    let onSpeak: () -> Void
    let onSave: () -> Void
    /// The snapshots draw the words as plain text: a field isn't drawn off screen.
    var drawn = false
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    /// The most lines it grows to before its words scroll: with its chips and Save it stays above the keyboard.
    static let mostLines = 6
    /// In once the box has grown to hold them, and out before it has closed over them.
    private static let quick = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.14)),
        removal: .opacity.animation(.easeOut(duration: 0.08)))
    /// One question goes before the next comes, so the two never show over each other.
    private static let question = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.1)),
        removal: .opacity.animation(.easeOut(duration: 0.1)))
    /// The closed box: 56 pt at the standard text size.
    private var above: CGFloat { 17 }

    /// - Parameters:
    ///   - prompt: "What's new with your friends?", "What's new with Noah?".
    ///   - open: being written in: the outline, the chips and Save show.
    ///   - tags, dates: what Nudge spots in the words.
    ///   - left: characters left, once the note is close to full; nil before.
    ///   - saving: Save is out, so it can't be tapped twice.
    public init(
        text: Binding<String>, prompt: String, open: Bool, typing: FocusState<Bool>.Binding, tags: [NoteTag] = [],
        dates: [NoteDate] = [], left: Int? = nil, saving: Bool = false, onSpeak: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) {
        _text = text
        self.prompt = prompt
        self.open = open
        self.typing = typing
        self.tags = tags
        self.dates = dates
        self.left = left
        self.saving = saving
        self.onSpeak = onSpeak
        self.onSave = onSave
    }

    private var blank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.row)
        VStack(alignment: .leading, spacing: 0) {
            // The field stays the same view open and closed, so the keyboard stays on it.
            words.font(NoteLineFont.words).foregroundStyle(NudgeColor.ink)
                .frame(maxWidth: .infinity, minHeight: ActionBox.lineHeight(textScale), alignment: .leading)
                .padding(.leading, NudgeSpace.l).padding(.trailing, open ? NudgeSpace.l : 52)
                .padding(.vertical, above)
            if open {
                if !tags.isEmpty || !dates.isEmpty {
                    NoteLine(tags: tags, dates: dates, addSpot: .never, act: nil) { EmptyView() }
                        .padding(.horizontal, NudgeSpace.l).padding(.top, -NudgeSpace.m).padding(.bottom, NudgeSpace.xs)
                        .transition(Self.quick)
                }
                bottom.transition(Self.quick)
            }
        }
        // Closing, its chips and Save never show past its edge.
        .clipShape(shape)
        .overlay(alignment: .topTrailing) {
            if !open { mic.padding(.trailing, 6).padding(.top, 6).transition(.opacity) }
        }
        .background(NudgeColor.settingsCard, in: shape)
        .overlay {
            ZStack {
                shape.strokeBorder(NudgeColor.settingsCardEdge).opacity(open ? 0 : 1)
                shape.strokeBorder(NudgeColor.inkSoft, lineWidth: 1.5).opacity(open ? 1 : 0)
            }
        }
        .contentShape(shape)
        // A tap beside the words starts writing too.
        .onTapGesture { typing.wrappedValue = true }
    }

    private var words: some View {
        ZStack(alignment: .topLeading) {
            // Its own text, as a field's prompt is cut to one line at the larger text sizes.
            if text.isEmpty {
                ZStack(alignment: .topLeading) {
                    Text(prompt).foregroundStyle(NudgeColor.inkSoft).fixedSize(horizontal: false, vertical: true)
                        .id(prompt).transition(Self.question)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            if drawn {
                Text(text)
            } else {
                TextField("", text: $text, axis: .vertical)
                    .lineLimit(1...Self.mostLines).focused(typing).accessibilityLabel(prompt)
            }
        }
    }

    private var bottom: some View {
        HStack(spacing: NudgeSpace.m) {
            mic
            Spacer(minLength: 0)
            if let left {
                Text("\(left) left").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityLabel("\(left) characters left")
            }
            Button(action: onSave) {
                Text("Save").font(NudgeFont.body(16, .bold, relativeTo: .body))
                    .padding(.horizontal, NudgeSpace.xxl).frame(minHeight: 44)
                    // Only the colours: its word would jump inside it as the box closes.
                    .animation(NudgeMotion.settle) { label in
                        label.foregroundStyle(blank ? NudgeColor.inkSoft : NudgeColor.paper)
                            .background(blank ? NudgeColor.noteTag : NudgeColor.ink, in: Capsule())
                    }
            }
            .buttonStyle(.plain)
            .disabled(blank || saving)
        }
        .padding(.leading, 6).padding([.trailing, .bottom], NudgeSpace.m)
    }

    private var mic: some View {
        Button(action: onSpeak) {
            Image(systemName: "mic").font(.system(size: 18, weight: .medium)).foregroundStyle(NudgeColor.inkSoft)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Talk instead")
    }
}

/// The first time in Notes, with none written yet (board "Notes as one list", 5): what Notes is for, and examples to
/// follow. A tap puts one in the box to change.
public struct NoteExamples: View {
    let examples: [String]
    let use: (String) -> Void

    public init(_ examples: [String], use: @escaping (String) -> Void) {
        self.examples = examples
        self.use = use
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text("Write down what your friends tell you, and Nudge can bring it up at the right time.")
                .font(NoteLineFont.words).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            NoteDayLabel("For example").padding(.top, NudgeSpace.s)
            ForEach(examples, id: \.self) { example in
                Button {
                    use(example)
                } label: {
                    Text(example).font(NudgeFont.body(16, .medium, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 18).padding(.vertical, NudgeSpace.m)
                        .background(NudgeColor.noteTag, in: RoundedRectangle(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Puts it in the box to change")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The box closed, asking about one friend, and open: with nothing typed, with what Nudge spotted, and close to full.
/// For the gallery, the previews and the snapshot test.
public struct NoteBoxStates: View {
    @FocusState private var typing: Bool

    public init() {}

    private func box(_ text: String, _ prompt: String = "What's new with your friends?", open: Bool = true) -> NoteBox {
        let priya = text.contains("Priya")
        var box = NoteBox(
            text: .constant(text), prompt: prompt, open: open, typing: $typing,
            tags: priya ? [.init(id: "priya", .friend(.priya, pips: nil))] : [],
            dates: priya ? [.init(shown: "Mon, Jan 11", reading: "", sure: true)] : [],
            left: text.count > 100 ? 42 : nil, onSpeak: {}, onSave: {})
        box.drawn = true
        return box
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            box("", open: false)
            box("", "What's new with Noah?", open: false)
            box("")
            box("Priya got the job! She starts on January 11")
            box(
                "Leo is training for a half marathon. He runs along the river before work and wants company on Sundays."
            )
        }
    }
}

/// The first time's words and examples, for the gallery, the previews and the snapshot test.
public struct NoteExamplesStates: View {
    public init() {}

    public var body: some View {
        NoteExamples(["Noah has an interview on Tuesday", "Priya can't eat peanuts", "Mom wants to see the lights"]) {
            _ in
        }
    }
}

#Preview("Note box") { ScrollView { NoteBoxStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage() }

#Preview("Note box, dark") {
    ScrollView { NoteBoxStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Note box, large text") {
    ScrollView { NoteBoxStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}

#Preview("First time") { NoteExamplesStates().padding(NudgeChrome.headerSide).nudgeSoftPage() }

#Preview("First time, dark") {
    NoteExamplesStates().padding(NudgeChrome.headerSide).nudgeSoftPage().preferredColorScheme(.dark)
}
