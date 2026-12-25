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
    /// How far under the words what follows them ends: who it's about and its dates.
    let below: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if page.text.isEmpty {
                Text(Self.prompt).font(NoteLineFont.words).lineSpacing(NoteLineFont.pageSpacing)
                    .foregroundStyle(.placeholder).allowsHitTesting(false).accessibilityHidden(true)
            }
            Words(page: page, text: page.text, typing: $typing, keyboard: keyboard, grown: grown, below: below)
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
    let below: CGFloat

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
        guard let field = early ?? holder.field else { return }
        field.below = below
        if field.typed { field.showBelowNext() }
        field.typed = false
        guard typing != holder.typing else { return }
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
            guard self.typing else { return }
            UIAccessibility.post(notification: .layoutChanged, argument: field)
            // What was pasted before may be longer than the screen.
            field.showBelowNext()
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
    /// You typed or pasted, and the page hasn't made room for it yet.
    var typed = false
    /// Edit opened it, to go on after the last word: also after one that comes from another phone before you type.
    var goesOn = false
    /// How far under the words who it's about and its dates end. The page keeps them in sight with the last line.
    var below: CGFloat = 0 { didSet { if below != oldValue, lineIsInSight { showBelowNext() } } }

    /// Between a line and the next.
    private static let betweenLines: CGFloat = 10

    init(_ page: NotePageStore) {
        self.page = page
        super.init(frame: .zero, textContainer: nil)
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        accessibilityLabel = NoteField.prompt
        delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(showBelowNext), name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("Only made in code") }

    /// Shows words that weren't typed here: spoken, split into lines, cut at the limit or read from the server.
    func show(_ words: String, in font: UIFont) {
        // What's typed here comes back the same and is left alone: setting it again would let go of what you've selected.
        guard words != self.words || font != shownIn else { return }
        shownIn = font
        let look: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor(NudgeColor.ink), .paragraphStyle: Self.style(after: 0),
        ]
        let at = selectedRange.location
        let shown = self.words as NSString
        let (before, after) = (shown.substring(to: at), shown.substring(from: at))
        // Undo knows places, not words: it would take out the letters now standing where yours were.
        if words != shown as String { undoManager?.removeAllActions() }
        let follows = lineIsInSight
        keepingThePage {
            attributedText = NSAttributedString(string: words, attributes: look)
            typingAttributes = look
            spaceLines()
            makeRoom()
            // The cursor stays after the same words, or before them when it's those above it that changed. Words you speak
            // go on on its line, and it goes along.
            let end = textStorage.length
            let along = after.isEmpty && (goesOn || !words.hasPrefix(before + "\n"))
            let moved = along || !words.hasPrefix(before) && words.hasSuffix(after)
            selectedRange = NSRange(location: moved ? end - (after as NSString).length : min(at, end), length: 0)
        }
        if follows { showBelowNext() }
    }

    /// For words that come by themselves. iOS puts the cursor at the end with them, says it moved, and moves the page to it
    /// or to the top. That isn't you going there, so the page stays.
    private func keepingThePage(_ change: () -> Void) {
        let page = scroll?.contentOffset
        delegate = nil
        change()
        delegate = self
        if let scroll, let page, scroll.contentOffset != page { scroll.contentOffset = page }
    }

    private static func style(after: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = NoteLineFont.pageSpacing
        style.paragraphSpacing = after
        return style
    }

    /// Leaves room between a line and the next. Only the look of the text changes, so the cursor and undo stay.
    private func spaceLines() {
        let words = (text ?? "").components(separatedBy: "\n")
        var at = 0
        textStorage.beginEditing()
        for (place, line) in words.enumerated() {
            let length = (line as NSString).length
            if place == words.count - 1 {
                space(NSRange(location: at, length: length), after: 0)
            } else {
                space(NSRange(location: at, length: length + 1), after: Self.betweenLines)
            }
            at += length + 1
        }
        textStorage.endEditing()
    }

    private func space(_ line: NSRange, after: CGFloat) {
        // A word half put together, as in Japanese, would be ended by this. The room comes with the whole word.
        guard line.length > 0, markedTextRange == nil || offered != nil else { return }
        var same = NSRange()
        let now = textStorage.attribute(
            .paragraphStyle, at: line.location, longestEffectiveRange: &same, in: line)
        if same == line, (now as? NSParagraphStyle)?.paragraphSpacing == after { return }
        textStorage.addAttribute(.paragraphStyle, value: Self.style(after: after), range: line)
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

    /// The rest of a word that iOS offers in grey after the cursor.
    private var offered: UITextRange? {
        guard let marked = markedTextRange, let cursor = selectedTextRange,
            compare(cursor.end, to: marked.start) == .orderedSame
        else { return nil }
        return marked
    }

    /// The words as typed. The rest of a word that iOS offers in grey after the cursor is in `text` too.
    private var words: String {
        guard let offered, let before = textRange(from: beginningOfDocument, to: offered.start),
            let after = textRange(from: offered.end, to: endOfDocument)
        else { return text }
        return (self.text(in: before) ?? "") + (self.text(in: after) ?? "")
    }

    /// How tall its words are at this width.
    func height(at width: CGFloat) -> CGFloat {
        sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    /// The page it's on; none while it waits above the screen.
    private var scroll: UIScrollView? {
        sequence(first: superview, next: \.?.superview).lazy.compactMap { $0 as? UIScrollView }.first
    }

    /// Grows around its words at once. iOS scrolls to the cursor before the page has done so, and says a cursor outside the
    /// field is at its top: the page would go there until the next letter.
    private func makeRoom() {
        // Above the screen it keeps its height: taller than the screen, its words would show over the page that's opening.
        guard scroll != nil else { return }
        frame.size.height = height(at: bounds.width)
        layoutIfNeeded()
    }

    /// Keeps the line you write on above the mic and Done. On the last line the row under the words too, when there's room
    /// for both.
    private func showBelow(animated: Bool) {
        guard isFirstResponder, let scroll, let cursor = selectedTextRange, cursor.isEmpty else { return }
        let line = caretRect(for: cursor.end)
        let room = scroll.bounds.inset(by: scroll.adjustedContentInset).height
        var foot = bounds.height + below
        // iOS leaves 3 points under the cursor.
        if caretRect(for: endOfDocument).minY > line.midY || foot - line.minY > room { foot = line.maxY + 3 }
        let shown = CGRect(x: 0, y: line.minY, width: 1, height: foot - line.minY)
        scroll.scrollRectToVisible(convert(shown, to: scroll), animated: animated)
    }

    /// Once the page has made room for the row, or iOS has set off to the cursor: it does when the keyboard is up, and
    /// again when its height changes, as with emoji.
    @objc func showBelowNext() {
        Task {
            guard let scroll, !scroll.isDragging, !scroll.isDecelerating else { return }
            // iOS doesn't scroll to a place the page has yet to grow to, and this can come first.
            scroll.window?.layoutIfNeeded()
            showBelow(animated: true)
        }
    }

    /// You see the line you write on, or the page is on its way there. If not, you're reading elsewhere in the note, and
    /// nothing that changes by itself moves the page.
    private var lineIsInSight: Bool {
        guard isFirstResponder, let scroll, let cursor = selectedTextRange else { return false }
        if scroll.isScrollAnimating { return true }
        let line = convert(caretRect(for: cursor.end), to: scroll)
        return scroll.bounds.inset(by: scroll.adjustedContentInset).contains(CGPoint(x: line.midX, y: line.midY))
    }

    func textViewDidChange(_ field: UITextView) {
        goesOn = false
        let before = page.text
        page.type(words)
        // iOS also calls this when it only offers a word in grey.
        typed = page.text != before
        spaceLines()
        makeRoom()
        showBelow(animated: false)
    }
    func textViewDidChangeSelection(_ field: UITextView) {
        // A letter moves the cursor before its field has the new height: `textViewDidChange` follows.
        if words == page.text { showBelow(animated: true) }
    }
    func textViewDidBeginEditing(_ field: UITextView) { typing(true) }
    func textViewDidEndEditing(_ field: UITextView) { typing(false) }
}
