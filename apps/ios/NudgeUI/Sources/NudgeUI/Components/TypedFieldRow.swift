import SwiftUI

/// A field row you type into, for a new promise's Day and Time while the keyboard walks them (`specs/014-quick-promise`;
/// board "Exploring · a faster new promise", frame 6): the row's icon, what's typed ("fri"), and on the right what
/// Return will take ("Fri 27"), in maroon, inside a maroon edge. The sheet shows it in place of the row's `FieldRow`
/// while the row has the keyboard. Return stays in the field and runs `onReturn`, so the keyboard never drops and
/// comes back up between steps.
public struct TypedFieldRow: View {
    let systemImage: String
    @Binding var text: String
    let prompt: String
    let label: String
    let answer: String?
    let typing: FocusState<Bool>.Binding
    let returnLabel: SubmitLabel
    let onReturn: () -> Void
    /// What the field shows: what was typed, set back to `text` a moment later whenever the two differ, so the field
    /// drops a Return it ran.
    @State private var shown = ""
    /// Off only for the snapshot test, which can't draw a text field: the words are drawn in its place.
    var isField = true
    /// How far the maroon edge sits inside the row.
    private let edgeInset = NudgeSpace.xs

    /// - Parameters:
    ///   - prompt: what it says before anything is typed ("Type a day").
    ///   - label: what VoiceOver calls the field ("Day").
    ///   - answer: what Return takes ("Fri 27"); nil when what's typed means nothing.
    ///   - typing: the field's keyboard, so the sheet can move it from row to row.
    ///   - returnLabel: what the Return key says: "next", or "done" on the last step.
    public init(
        systemImage: String, text: Binding<String>, prompt: String, label: String, answer: String?,
        typing: FocusState<Bool>.Binding, returnLabel: SubmitLabel = .next, onReturn: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        _text = text
        self.prompt = prompt
        self.label = label
        self.answer = answer
        self.typing = typing
        self.returnLabel = returnLabel
        self.onReturn = onReturn
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: systemImage).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.maroon)
                .frame(width: 22).accessibilityHidden(true)
            if isField { field } else { drawnWords }
            if let answer {
                Text(answer).font(NudgeFont.link).foregroundStyle(NudgeColor.maroon).fixedSize()
                    .accessibilityHidden(true)
            }
        }
        // The edge sits a little inside the row, so a card's rounded clip and the hairline between its rows never cut
        // it (Tim, 2026-12-16), while the icon and words stay where the row's `FieldRow` has them and the row keeps its
        // 50 points.
        .padding(.horizontal, NudgeSpace.l - edgeInset)
        .frame(minHeight: 50 - 2 * edgeInset)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.maroon, lineWidth: 1.5))
        .padding(edgeInset)
    }

    private var field: some View {
        TextField(
            label,
            text: Binding {
                shown
            } set: { new in
                // One line: Return runs the next step instead of adding a line. Words pasted on several lines keep
                // their first, and aren't a Return (from /code-review on #507). The field shows what was typed, then
                // the words a moment later, so a Return that didn't move on doesn't stay in it (Claude review on #511).
                shown = new
                if ReturnKey.pressed(old: text, new: new) {
                    onReturn()
                } else {
                    text = ReturnKey.firstLine(new)
                }
                if new != text { Task { await SheetKeyboard.afterAFrame { shown = text } } }
            },
            prompt: Text(prompt).foregroundStyle(NudgeColor.quiet), axis: .vertical
        )
        .lineLimit(1)
        .font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .submitLabel(returnLabel)
        .focused(typing)
        // Its name ("Day"), which the prompt would otherwise stand in for once something is typed.
        .accessibilityLabel(label)
        .accessibilityHint(answer.map { "Return picks \($0)" } ?? "")
        .onChange(of: text, initial: true) { _, now in if now != shown { shown = now } }
    }

    private var drawnWords: some View {
        Text(text.isEmpty ? prompt : text).font(NudgeFont.textStrong)
            .foregroundStyle(text.isEmpty ? NudgeColor.quiet : NudgeColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    fileprivate func drawn(_ isField: Bool) -> TypedFieldRow {
        var row = self
        row.isField = isField
        return row
    }
}

/// The Day row as the board shows it ("fri", Return takes Fri 27), the Time row with nothing typed yet, words that mean
/// no day, and the row in a card: between two rows, and alone, where the card's corners would clip an edge drawn to it.
public struct TypedFieldRowStates: View {
    @State private var day = "fri"
    @State private var time = ""
    @State private var nonsense = "xyz"
    @State private var inCard = ""
    /// One keyboard each, so a tap gives that row the keyboard.
    @FocusState private var dayTyping: Bool
    @FocusState private var timeTyping: Bool
    @FocusState private var nonsenseTyping: Bool
    @FocusState private var inCardTyping: Bool
    let fields: Bool

    /// - Parameter fields: off for the snapshot test, which can't draw a text field.
    public init(fields: Bool = true) { self.fields = fields }

    public var body: some View {
        VStack(spacing: NudgeSpace.m) {
            TypedFieldRow(
                systemImage: "calendar", text: $day, prompt: "Type a day", label: "Day", answer: "Fri 27",
                typing: $dayTyping
            ) {}.drawn(fields)
            TypedFieldRow(
                systemImage: "clock", text: $time, prompt: "Type a time", label: "Time", answer: "No time",
                typing: $timeTyping
            ) {}.drawn(fields)
            TypedFieldRow(
                systemImage: "calendar", text: $nonsense, prompt: "Type a day", label: "Day", answer: nil,
                typing: $nonsenseTyping
            ) {}.drawn(fields)
            // In a card between two rows, as the sheet shows it: the edge whole all the way round.
            FieldGroup {
                FieldRow(systemImage: "person.2", value: "Sam")
                TypedFieldRow(
                    systemImage: "calendar", text: $inCard, prompt: "Type a day", label: "Day", answer: "Today",
                    typing: $inCardTyping
                ) {}.drawn(fields)
                FieldRow(systemImage: "clock", value: "Add a time", trailing: .link("Optional"))
            }
            FieldGroup {
                TypedFieldRow(
                    systemImage: "clock", text: $time, prompt: "Type a time", label: "Time", answer: "No time",
                    typing: $timeTyping
                ) {}.drawn(fields)
            }
        }
    }
}

#Preview("Typed field row: a day typed, a time to type, no match") {
    TypedFieldRowStates().padding().nudgeSoftPage()
}

#Preview("Typed field row, dark") {
    TypedFieldRowStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}
