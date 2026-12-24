import NudgeUI
import SwiftUI

/// A note's words on its page, to read and to type in.
struct NoteField: View {
    static let prompt = "What's new with your friends?"
    let page: NotePageStore
    /// The keyboard is up for these words. Set it to bring it up, after the last word, or to put it away.
    @Binding var typing: Bool
    let keyboard: EarlyKeyboard
    /// The page has stopped growing. Until then its field, if it has the keyboard already, stays on the window.
    let grown: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if page.text.isEmpty {
                Text(Self.prompt).font(NoteLineFont.words).lineSpacing(NoteLineFont.pageSpacing)
                    .foregroundStyle(.placeholder).allowsHitTesting(false).accessibilityHidden(true)
            }
            Words(page: page, text: page.text, typing: $typing, keyboard: keyboard, grown: grown)
        }
    }
}

/// A text view of ours rather than a `TextField`: one that has the keyboard can move into the page, and its words can be
/// styled one by one.
private struct Words: UIViewRepresentable {
    let page: NotePageStore
    let text: String
    @Binding var typing: Bool
    let keyboard: EarlyKeyboard
    let grown: Bool

    func makeUIView(context: Context) -> Holder {
        let holder = Holder()
        holder.take(NoteTextView(page), typing: $typing)
        // Once the field on the window has lost the keyboard, the page doesn't ask for it back: it may be another page's.
        if let early = keyboard.field(for: page) { holder.follow(early, typing: $typing) }
        return holder
    }

    func updateUIView(_ holder: Holder, context: Context) {
        if grown, let early = keyboard.give(to: page) { holder.take(early, typing: $typing) }
        let font = NoteLineFont.words.resolve(in: context.environment.fontResolutionContext).ctFont as UIFont
        let early = keyboard.field(for: page)
        early?.show(text, in: font)
        holder.field?.show(text, in: font)
        // Until the page has the field you type in, a tap on the words would give the keyboard to the one it replaces.
        holder.field?.isUserInteractionEnabled = early == nil
        guard let field = early ?? holder.field, typing != holder.typing else { return }
        holder.typing = typing
        // Not while the page is being drawn: the field tells the page about it at once.
        Task { [typing] in field.keyboard(up: typing) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView holder: Holder, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, let field = holder.field else { return nil }
        return CGSize(width: width, height: field.height(at: width))
    }

    /// Where the page keeps its field.
    final class Holder: UIView {
        private(set) var field: NoteTextView?
        /// `typing` as last asked for here or told to the page: only a change moves the keyboard.
        var typing = false

        /// The page knows from here on when this field gets the keyboard or loses it.
        func follow(_ field: NoteTextView, typing: Binding<Bool>) {
            field.typing = { [weak self] up in
                self?.typing = up
                typing.wrappedValue = up
            }
        }

        func take(_ field: NoteTextView, typing: Binding<Bool>) {
            self.field?.removeFromSuperview()
            self.field = field
            follow(field, typing: typing)
            field.frame = bounds
            field.accessibilityElementsHidden = false
            // Straight from the window, never removed in between, so it keeps the keyboard.
            addSubview(field)
            self.typing = field.isFirstResponder
            if self.typing { UIAccessibility.post(notification: .layoutChanged, argument: field) }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            field?.frame = bounds
        }
    }
}

final class NoteTextView: UITextView, UITextViewDelegate {
    let page: NotePageStore
    /// The keyboard came up for this field, or went.
    var typing: (_ up: Bool) -> Void = { _ in }
    private var shownIn: UIFont?

    init(_ page: NotePageStore) {
        self.page = page
        super.init(frame: .zero, textContainer: nil)
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        accessibilityLabel = NoteField.prompt
        delegate = self
    }

    required init?(coder: NSCoder) { fatalError("Only made in code") }

    /// Shows words that weren't typed here: spoken, split into lines, cut at the limit or read from the server.
    func show(_ words: String, in font: UIFont) {
        // What's typed here comes back the same and is left alone: setting it again would let go of what you've selected.
        guard words != self.words || font != shownIn else { return }
        shownIn = font
        let spaced = NSMutableParagraphStyle()
        spaced.lineSpacing = NoteLineFont.pageSpacing
        let look: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor(NudgeColor.ink), .paragraphStyle: spaced,
        ]
        let at = selectedRange.location
        let shown = self.words as NSString
        let (before, after) = (shown.substring(to: at), shown.substring(from: at))
        // Undo knows places, not words: it would take out the letters now standing where yours were.
        if words != shown as String { undoManager?.removeAllActions() }
        attributedText = NSAttributedString(string: words, attributes: look)
        typingAttributes = look
        // The cursor stays after the same words, or before them when it's those above it that changed.
        let end = textStorage.length
        let moved = !words.hasPrefix(before) && words.hasSuffix(after)
        selectedRange = NSRange(location: moved ? end - (after as NSString).length : min(at, end), length: 0)
    }

    func keyboard(up: Bool) {
        guard up != isFirstResponder else { return }
        guard up else {
            resignFirstResponder()
            return
        }
        selectedRange = NSRange(location: textStorage.length, length: 0)
        becomeFirstResponder()
    }

    /// The words as typed. The rest of a word that iOS offers in grey after the cursor is in `text` too.
    private var words: String {
        guard let offered = markedTextRange, let cursor = selectedTextRange,
            compare(cursor.end, to: offered.start) == .orderedSame,
            let before = textRange(from: beginningOfDocument, to: offered.start),
            let after = textRange(from: offered.end, to: endOfDocument)
        else { return text }
        return (self.text(in: before) ?? "") + (self.text(in: after) ?? "")
    }

    /// How tall its words are at this width.
    func height(at width: CGFloat) -> CGFloat {
        sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    func textViewDidChange(_ field: UITextView) {
        page.type(words)
        // iOS scrolls to the cursor before the page has grown around the words. With a new line still outside the field, it
        // would go to the top of the page until the next letter.
        frame.size.height = height(at: bounds.width)
        layoutIfNeeded()
    }
    func textViewDidBeginEditing(_ field: UITextView) { typing(true) }
    func textViewDidEndEditing(_ field: UITextView) { typing(false) }
}
