import SwiftUI

/// The sparkle that stands in for Nudge's mark in the action bar until Tim OKs `NudgeMark` (spec 010, I1).
public struct NudgeSparkle: View {
    let size: CGFloat

    public init(size: CGFloat = 18) { self.size = size }

    public var body: some View {
        Image(systemName: "sparkle").font(.system(size: size, weight: .semibold)).foregroundStyle(NudgeColor.maroon)
            .accessibilityHidden(true)
    }
}

/// The action bar on Today (spec 009, F9): "Tell Nudge anything…" with Nudge's mark; tap the words to type, the mic to
/// talk. Both grow it into the `ActionBox` on the keyboard: give the pill, the `ActionOrb` and the box one
/// `glassEffectID`.
public struct ActionBar: View {
    let onSoftPage: Bool
    let onType: () -> Void
    let onSpeak: () -> Void

    public init(onSoftPage: Bool = false, onType: @escaping () -> Void = {}, onSpeak: @escaping () -> Void = {}) {
        self.onSoftPage = onSoftPage
        self.onType = onType
        self.onSpeak = onSpeak
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button(action: onType) {
                HStack(spacing: NudgeSpace.s) {
                    NudgeSparkle(size: 17)
                    Text("Tell Nudge anything…").font(NudgeFont.body(16, .regular, relativeTo: .body))
                        .foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, NudgeSpace.l)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tell Nudge anything")
            Button(action: onSpeak) {
                Image(systemName: "mic.fill").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NudgeColor.maroon)
                    .frame(width: 40, height: 40)
                    .background(NudgeColor.maroon.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 5)
            .accessibilityLabel("Talk to Nudge")
        }
        .frame(maxWidth: .infinity)
        // At least the row's height; it grows with the largest text sizes rather than clipping its words.
        .frame(minHeight: NudgeChrome.rowHeight)
        .fixedSize(horizontal: false, vertical: true)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: onSoftPage)
    }
}

/// The action bar on Friends, Coming up and Notes (spec 009): Nudge as a small glass orb with its mark. Tapping it grows
/// it into the `ActionBox`.
public struct ActionOrb: View {
    let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            NudgeSparkle(size: 19)
                .frame(width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: true)
        .accessibilityLabel("Tell Nudge anything")
    }
}

/// "Tell Nudge anything…", then each example, fading from one to the next.
private struct ExampleLines: View {
    let examples: [String]
    @State private var turn = 0

    var body: some View {
        let lines = ["Tell Nudge anything…"] + examples.map { "Try “\($0)”" }
        Text(lines[turn % lines.count])
            .font(NudgeFont.body(17, .regular, relativeTo: .body)).foregroundStyle(NudgeColor.inkSoft)
            .lineLimit(2)
            .id(turn).transition(.opacity)
            .allowsHitTesting(false).accessibilityHidden(true)
            .task {
                while (try? await Task.sleep(for: .seconds(4))) != nil {
                    withAnimation(.easeInOut(duration: 0.4)) { turn += 1 }
                }
            }
    }
}

/// The box docked on the keyboard (spec 009), under `MakeChips`, which make one by hand with no AI. Roomy
/// like a compose box, two lines tall when empty, it grows as the words wrap up to `tallest`, then scrolls (Tim,
/// 2026-12-15). Its button is the mic while it's empty, send once there are words, and stop while listening, in the
/// box's bottom-right corner.
///
/// While a part of a chat card is being changed (spec 010, "Changing a card by hand") the box is that part's editor:
/// the `EditBar` on top, white with a maroon edge, one line tall to start, and ✓ in the button's place.
public struct ActionBox: View {
    /// The box as the editor of one part of a chat card: its words go on the card, not to Nudge.
    public struct Editing {
        let title: String
        let placeholder: String
        let returnKeeps: Bool
        let canKeep: Bool
        let cancel: () -> Void
        let keep: () -> Void

        /// - Parameters:
        ///   - title: "Changing the words", "Changing the details", "Adding details".
        ///   - placeholder: shown while it's empty ("Anything to remember for it").
        ///   - returnKeeps: Return keeps it, as ✓ does (the words, one line); otherwise Return adds a line (Details).
        ///   - canKeep: ✓ can be tapped; faded while there's nothing to keep.
        ///   - cancel: × in the bar: the part goes back as it was.
        ///   - keep: ✓, or Return when `returnKeeps`.
        public init(
            title: String, placeholder: String, returnKeeps: Bool, canKeep: Bool, cancel: @escaping () -> Void,
            keep: @escaping () -> Void
        ) {
            self.title = title
            self.placeholder = placeholder
            self.returnKeeps = returnKeeps
            self.canKeep = canKeep
            self.cancel = cancel
            self.keep = keep
        }
    }

    /// The line under the editor's title.
    public static let editingDetail = "Goes on the card, not to Nudge."

    @Binding var text: String
    let listening: Bool
    let onSoftPage: Bool
    let typing: FocusState<Bool>.Binding
    let onSpeak: () -> Void
    let onSend: () -> Void
    let tallest: CGFloat?
    let editing: Editing?
    let onStop: (() -> Void)?
    let names: [NSRange]
    let cursor: Binding<NSRange>?
    let examples: [String]
    /// The same place, as SwiftUI's field has it: a new one moves the field's cursor there.
    @State private var place = Place()
    /// Where the field last said the cursor is.
    @State private var reported: NSRange?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.nudgeOnGlass) private var onGlass
    /// The reader's text size, on the same curve as the words' `relativeTo: .body`.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1
    /// Return was typed on a one-line part: the field still holds its line break.
    @State private var returned = false
    /// A paste with a line break, until the field redraws: it sends one twice, and the second isn't a Return.
    @State private var pasted: String?
    /// What was typed, when the screen made other words of it (a whole name taken out), until the field redraws: the field
    /// sends it twice, and the second time put the letters back.
    @State private var changed: String?
    /// The words as your typing last left them.
    @State private var typed: String?
    /// The height of a card's words before Return, as they wrap; nil until the editor has been measured.
    @State private var wordsHeight: CGFloat?

    /// Above and below the words.
    private static let inside: CGFloat = 16
    /// Between the button and the box's edges: its bottom-right corner.
    private static let corner: CGFloat = 8

    /// - Parameters:
    ///   - listening: talking instead of typing: "Listening…" in place of the field, and stop as the button.
    ///   - typing: the field's focus, so the screen can raise and lower the keyboard with the box.
    ///   - onSend: send, or stop while listening.
    ///   - tallest: the most the box grows to: half the room above the keyboard. `nil` until that's known: five lines.
    ///   - editing: the box is the editor of a part of a chat card; nil for talking to Nudge.
    ///   - onStop: while Nudge works on an answer, Send is Stop (spec 010, "Word by word"); nil the rest of the time.
    ///   - names: where the friends picked with @ stand in `text`, in UTF-16: marked.
    ///   - cursor: where the cursor is, or what's selected, in UTF-16. Set, it moves there: set it with any words you
    ///     put in the box. Nil, the cursor goes after them.
    ///   - examples: things you could say, shown one after another while the box is empty (spec 010, item 11).
    public init(
        text: Binding<String>, listening: Bool, onSoftPage: Bool, typing: FocusState<Bool>.Binding,
        onSpeak: @escaping () -> Void, onSend: @escaping () -> Void, tallest: CGFloat? = nil, editing: Editing? = nil,
        onStop: (() -> Void)? = nil, names: [NSRange] = [], cursor: Binding<NSRange>? = nil, examples: [String] = []
    ) {
        _text = text
        self.listening = listening
        self.onSoftPage = onSoftPage
        self.typing = typing
        self.onSpeak = onSpeak
        self.onSend = onSend
        self.tallest = tallest
        self.editing = editing
        self.onStop = onStop
        self.names = names
        self.cursor = cursor
        self.examples = examples
    }

    /// The examples stand in for the field's own prompt, which stays for VoiceOver.
    private var showsExamples: Bool { editing == nil && text.isEmpty && !examples.isEmpty && !reduceMotion }

    /// One line of the box's words: DM Sans 17's own line height, at the reader's text size.
    private var lineHeight: CGFloat { Self.lineHeight(textScale) }

    /// One line of the box's words at `textScale`, the reader's text size on the `.body` curve.
    static func lineHeight(_ textScale: CGFloat) -> CGFloat {
        NudgeFonts.register()
        let font = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: "DM Sans"]), size: 17)
        return font.lineHeight * textScale
    }

    /// The empty box's height: its two lines and the room above and below them. The listening bar takes the same.
    static func emptyHeight(_ textScale: CGFloat) -> CGFloat { 2 * lineHeight(textScale) + 2 * inside }

    /// The most lines that fit in `tallest`, never fewer than the two it starts with.
    private var mostLines: Int {
        guard let tallest else { return 5 }
        return max(2, Int((tallest - 2 * Self.inside) / lineHeight))
    }

    private var talks: Bool { !listening && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// One box for both jobs, with one text field: with a field each, the keyboard went down and came back up between
    /// them.
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: editing == nil ? 25 : 24)
        VStack(spacing: 0) {
            if let editing {
                EditBar(title: editing.title, detail: Self.editingDetail, cancel: editing.cancel)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
                    // Seen only while the words are clear of it: they crossed as the box opened and closed.
                    .transition(
                        .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.15).delay(0.1)), removal: .identity))
            }
            HStack(alignment: .bottom, spacing: NudgeSpace.s) {
                Group {
                    if listening {
                        HStack(spacing: NudgeSpace.s) {
                            ListeningBars(still: reduceMotion)
                            Text("Listening…").font(NudgeFont.body(17, .regular, relativeTo: .body))
                                .foregroundStyle(NudgeColor.inkSoft)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        field
                    }
                }
                // Listening keeps the empty box's two lines, so the box doesn't jump.
                .frame(minHeight: (editing == nil ? 2 : 1) * lineHeight)
                .padding(.vertical, editing == nil ? Self.inside : 14)
                // One place for both, which moves as one: without the group ✓ slid through the box's edge both ways.
                ZStack {
                    if let editing {
                        KeepButton(enabled: editing.canKeep) { asTyped(editing.keep) }
                    } else {
                        button
                    }
                }
                .geometryGroup()
                .padding(.bottom, Self.corner)
            }
            .padding(.leading, editing == nil ? 18 : NudgeSpace.l).padding(.trailing, Self.corner)
        }
        // There all along and only seen or not: taken out as the box went down, the edge stayed behind over the card.
        .background {
            shape.fill(NudgeColor.paper).shadow(color: NudgeColor.maroon.opacity(0.15), radius: 8, y: 4)
                .opacity(editing == nil ? 0 : 1)
        }
        .nudgeChromeGlass(in: shape, onSoftPage: onSoftPage, interactive: false, shown: editing == nil)
        .overlay {
            shape.strokeBorder(NudgeColor.maroon, lineWidth: 1.5).opacity(editing == nil ? 0 : 1)
                .allowsHitTesting(false)
        }
    }

    /// Your words to Nudge, or the card's while the box is its editor. It grows upward as the words wrap, up to
    /// `tallest` or the editor's 5 lines (spec 010, "Changing a card by hand"), then scrolls.
    private var field: some View {
        TextField(
            editing?.placeholder ?? "Tell Nudge anything…", text: editing.map(editedText) ?? yourWords,
            selection: Binding {
                place.selection
            } set: {
                place.selection = $0
                tellCursor()
            },
            // iOS's own grey is too faint on the clear box. Clear under the examples, which are drawn over it.
            prompt: showsExamples || (onGlass && editing == nil)
                ? Text("Tell Nudge anything…").foregroundStyle(showsExamples ? .clear : NudgeColor.inkSoft) : nil,
            axis: .vertical
        )
        .font(NudgeFont.body(17, .regular, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
        .tint(editing == nil ? nil : NudgeColor.maroon)
        .lineLimit(editing == nil ? 2...mostLines : 1...5)
        .background { MarkedNames(text: text, names: editing == nil ? names : []) }
        .overlay(alignment: .topLeading) { if showsExamples { ExampleLines(examples: examples) } }
        // Opened with words in it, the field would put the cursor after their first letter.
        .onAppear {
            let range = cursor.flatMap { Range($0.wrappedValue, in: text) } ?? text.endIndex..<text.endIndex
            place = Place(TextSelection(range: range))
        }
        .onChange(of: text) {
            // Other words than you typed, as when a card's open: you go on after them. With a `cursor`, whoever wrote them
            // says where.
            guard cursor == nil, text != typed else { return }
            Task { place = Place(TextSelection(insertionPoint: text.endIndex)) }
        }
        .onChange(of: cursor?.wrappedValue) { before, _ in
            // Where it is now, and only if the field didn't say so itself: you may have typed on, and the next letters would go
            // before the last one ("Dinner wih t").
            guard let range = cursor?.wrappedValue, before == nil || range != reported else { return }
            // Once the field has the words: in the same moment as other words, it stays where it was.
            Task {
                guard let there = Range(range, in: text) else { return }
                place = Place(TextSelection(range: there))
                report(range)
            }
        }
        .submitLabel(editing?.returnKeeps == true ? .done : .return)
        .focused(typing)
        .onGeometryChange(for: CGFloat?.self) { [open = editing != nil] in
            open ? $0.size.height : nil
        } action: {
            if editing == nil || !returned { wordsHeight = $0 }
        }
        // The field holds Return's line break until the box closes. Not held at its height, the box got a line taller
        // first; Return in the editor's first instant holds it at one line.
        .frame(maxHeight: returned && editing != nil ? wordsHeight ?? lineHeight : nil, alignment: .top)
    }

    /// Your words to Nudge, as typed.
    private var yourWords: Binding<String> {
        Binding {
            text
        } set: { new in
            guard new != changed else { return }
            text = new
            typed = text
            guard text != new else { return }
            changed = new
            Task { changed = nil }
        }
    }

    /// Says where the cursor is, a turn later: the field moves it before it hands over the words. Not in an `onChange`:
    /// SwiftUI drops those when you type faster than it redraws.
    private func tellCursor() {
        let before = cursor?.wrappedValue
        Task {
            // Set since, with other words, as when a whole name went: it goes there.
            guard let range = selected, cursor?.wrappedValue == before else { return }
            report(range)
        }
    }

    private func report(_ range: NSRange) {
        reported = range
        if cursor?.wrappedValue != range { cursor?.wrappedValue = range }
    }

    /// `place`, counted as `cursor` is.
    private var selected: NSRange? {
        guard case .selection(let range) = place.selection?.indices, range.upperBound <= text.endIndex
        else { return nil }
        return NSRange(range, in: text)
    }

    /// The words as typed. A one-line part takes no line breaks: a pasted one is a space, and Return, wherever the
    /// cursor is, keeps the words when ✓ would: a turn later, once the field is held at its height. On empty words it
    /// does nothing, and the redraw takes its line break back out.
    private func editedText(_ editing: Editing) -> Binding<String> {
        Binding {
            text
        } set: { new in
            defer { typed = text }
            guard editing.returnKeeps else {
                text = new
                return
            }
            let isReturn = new != pasted && ReminderTextField.returned(old: text, typed: new)
            text = isReturn ? new.filter { !$0.isNewline } : ReminderTextField.fitted(new, limit: .max)
            guard isReturn else {
                guard new.contains(where: \.isNewline) else { return }
                pasted = new
                Task { pasted = nil }
                return
            }
            returned = true
            Task {
                if editing.canKeep { editing.keep() }
                // Here, not once the box is seen closed: opened again before that, it kept the line break, and the next
                // Return looked like a paste.
                returned = false
            }
        }
    }

    /// Send and ✓ act on what you typed, without the rest of a word that iOS offers in grey: the field counts it in.
    private func asTyped(_ action: () -> Void) {
        let all = text
        let box = TypedWords(all)
        UIApplication.shared.sendAction(#selector(UITextView.leaveOutOffer), to: nil, from: box, for: nil)
        guard box.words != all else { return action() }
        text = box.words
        action()
        // Not sent, as before you've allowed AI: the field stays as it is. Changed, the keyboard finishes the word itself
        // and leaves the cursor inside it ("On Sund|ay").
        if text == box.words { text = all }
    }

    @ViewBuilder private var button: some View {
        if let onStop, !listening { stopButton(onStop) } else { sendButton }
    }

    /// Stop while Nudge works: ink, with a square, as the board draws it.
    private func stopButton(_ stop: @escaping () -> Void) -> some View {
        Button(action: stop) {
            Image(systemName: "stop.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(NudgeColor.onFill)
                .frame(width: 36, height: 36)
                .background(NudgeColor.toast, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop")
    }

    private var sendButton: some View {
        Button {
            if talks { onSpeak() } else { asTyped(onSend) }
        } label: {
            Image(systemName: listening ? "stop.fill" : talks ? "mic.fill" : "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(talks ? NudgeColor.maroon : .white)
                .frame(width: 36, height: 36)
                .background(talks ? NudgeColor.maroon.opacity(0.12) : NudgeColor.maroonFill, in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: talks)
        .accessibilityLabel(listening ? "Stop" : talks ? "Talk instead" : "Send")
    }
}

/// Where the field has the cursor. A class, so that keeping what the field says doesn't redraw the box: it says so before
/// it hands over the letter, and a redraw between the two put the cursor back a letter ("Dinner wih Leo t").
private final class Place {
    var selection: TextSelection?
    init(_ selection: TextSelection? = nil) { self.selection = selection }
}

/// The box's words, on their way through the field that has the keyboard.
private final class TypedWords: NSObject {
    var words: String
    init(_ words: String) { self.words = words }
}

extension UITextView {
    /// The rest of a word that iOS offers in grey. It's marked text, as a letter the keyboard is still building is, but it
    /// starts at the cursor.
    var offered: NSRange? {
        guard let marked = markedTextRange, let cursor = selectedTextRange,
            compare(cursor.end, to: marked.start) == .orderedSame
        else { return nil }
        return NSRange(
            location: offset(from: beginningOfDocument, to: marked.start),
            length: offset(from: marked.start, to: marked.end))
    }

    /// The words as typed: `text` has what iOS offers in it too. With a keyboard that builds its letters, as in Japanese,
    /// nothing is left out: you can move the cursor in front of those.
    public var typedWords: String {
        guard let offered, let language = textInputMode?.primaryLanguage,
            Locale.Language(identifier: language).script == .latin
        else { return text }
        return (text as NSString).replacingCharacters(in: offered, with: "")
    }

    @objc fileprivate func leaveOutOffer(_ box: TypedWords) {
        if box.words == text { box.words = typedWords }
    }
}

/// A few bars breathing while Nudge listens; still with Reduce Motion.
struct ListeningBars: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(paused: still)) { context in
            let time = still ? 0 : context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule().fill(NudgeColor.maroon)
                        .frame(width: 3, height: 6 + 12 * abs(sin(time * 3 + Double(index) * 0.9)))
                }
            }
            .frame(height: 20)
        }
        .accessibilityHidden(true)
    }
}

/// Today's reminders (spec 009): a checklist and how many are left, beside the action bar. Tapping it, or swiping up on
/// it, opens the reminders tray from it. Reminders show only on Today.
public struct RemindersButton: View {
    let left: Int?
    let open: Bool
    let action: () -> Void

    /// - Parameters:
    ///   - left: reminders still to do today; `nil` hides the number (before F11, when there are none to count).
    ///   - open: the tray is open: the button turns berry.
    public init(left: Int?, open: Bool = false, action: @escaping () -> Void) {
        self.left = left
        self.open = open
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "checklist").font(.system(size: 16, weight: .semibold))
                if let left {
                    Text("\(left)").font(NudgeFont.body(16, .bold, relativeTo: .callout))
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(open ? NudgeColor.maroon : NudgeColor.ink)
            .frame(minWidth: 66, minHeight: NudgeChrome.rowHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: false)
        // A swipe up opens it too, like the tray it replaces. Once a finger moves, the swipe wins over the tap, so one
        // touch never runs both (from code review).
        .highPriorityGesture(
            DragGesture(minimumDistance: 10).onEnded { swipe in
                if swipe.translation.height < -20 && !open { action() }
            }
        )
        .accessibilityLabel(left.map { "Reminders, \($0) left" } ?? "Reminders")
    }
}

#Preview("Action bar: Today's pill and reminders, the orb") {
    VStack(spacing: NudgeSpace.l) {
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: 2) {}
        }
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: nil, open: true) {}
        }
    }
    .padding().frame(maxHeight: .infinity, alignment: .bottom).nudgeSky()
}

#Preview("The box: empty, words, long words (to 220 pt), listening, Stop") {
    @Previewable @State var empty = ""
    @Previewable @State var words = "Dinner with Priya Friday"
    @Previewable @State var long = String(
        repeating: "Remind me to bring Sam's jersey to the game on Thursday. ", count: 4)
    @Previewable @FocusState var typing: Bool
    VStack(spacing: NudgeSpace.xl) {
        ForEach(Array([$empty, $words, $long].enumerated()), id: \.offset) { _, text in
            ActionBox(
                text: text, listening: false, onSoftPage: true, typing: $typing,
                onSpeak: {}, onSend: {}, tallest: 220)
        }
        ActionBox(
            text: $empty, listening: true, onSoftPage: true, typing: $typing, onSpeak: {},
            onSend: {})
        // In a chat: what you could say, one after another.
        ActionBox(
            text: $empty, listening: false, onSoftPage: true, typing: $typing, onSpeak: {}, onSend: {},
            examples: ["Dinner with Noah Friday at 7", "Remind me to call Mom Sunday"])
        // While Nudge works: Stop.
        ActionBox(
            text: $empty, listening: false, onSoftPage: true, typing: $typing, onSpeak: {}, onSend: {}, onStop: {})
        ActionOrb {}
    }
    .padding(NudgeChrome.keyboardInset).nudgeSoftPage()
}

#Preview("Action bar, dark") {
    @Previewable @State var words = "Call Leo Sunday"
    @Previewable @FocusState var typing: Bool
    VStack(spacing: NudgeSpace.l) {
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: 1) {}
        }
        ActionBox(
            text: $words, listening: false, onSoftPage: true, typing: $typing, onSpeak: {},
            onSend: {})
        ActionOrb {}
    }
    .padding().nudgeSoftPage().preferredColorScheme(.dark)
}
