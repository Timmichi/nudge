import NudgeUI
import SwiftUI

/// A note's words on its page, to read and to type in, with who each line is about and its dates under that line (Tim,
/// 2026-12-24).
struct NoteField: View {
    static let prompt = "What's new with your friends?"
    let page: NotePageStore
    /// What shows under each line with words.
    let chips: [NoteLineChips]
    /// A tap in a chip's menu, and the line it's under.
    let act: (_ action: NoteLineAction, _ line: String) -> Void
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
            Words(
                page: page, text: page.text, chips: chips, act: act, typing: $typing, keyboard: keyboard, grown: grown)
        }
    }
}

/// A text view of ours rather than a `TextField`: one that has the keyboard can move into the page, and its words can be
/// styled one by one.
private struct Words: UIViewRepresentable {
    let page: NotePageStore
    let text: String
    let chips: [NoteLineChips]
    let act: (NoteLineAction, String) -> Void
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
        holder.show(chips, in: font, act: act)
        // Until the page has the field you type in, a tap on the words would give the keyboard to the one it replaces.
        holder.field?.isUserInteractionEnabled = early == nil
        guard let field = early ?? holder.field, typing != holder.typing else { return }
        holder.typing = typing
        // Not while the page is being drawn: the field tells the page about it at once.
        Task { [typing] in field.keyboard(up: typing) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView holder: Holder, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0, let field = holder.field else { return nil }
        holder.makeRoom(at: width)
        return CGSize(width: width, height: field.height(at: width))
    }

    /// Where the page keeps its field, and each line's chips over the room the field leaves for them.
    final class Holder: UIView {
        private final class Row {
            let look: String
            let view: any UIView & UIContentView
            /// Its height, and the width it was measured at.
            var measured: (height: CGFloat, width: CGFloat)?

            init(look: String, view: any UIView & UIContentView) {
                self.look = look
                self.view = view
            }
        }

        private(set) var field: NoteTextView?
        /// By line id.
        private var rows: [String: Row] = [:]
        private var font: UIFont?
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
            field.laidOut = { [weak self] in self?.placeRows() }
            field.frame = bounds
            field.accessibilityElementsHidden = false
            // Straight from the window, never removed in between, so it keeps the keyboard.
            insertSubview(field, at: 0)
            self.typing = field.isFirstResponder
            if self.typing { UIAccessibility.post(notification: .layoutChanged, argument: field) }
        }

        func show(_ chips: [NoteLineChips], in font: UIFont, act: @escaping (NoteLineAction, String) -> Void) {
            // Another text size: every row is measured again.
            if font != self.font { for row in rows.values { row.measured = nil } }
            self.font = font
            for line in chips where rows[line.id]?.look != line.look {
                let look = UIHostingConfiguration {
                    NoteLine(tags: line.tags, dates: line.dates, offersSplit: line.offersSplit) {
                        act($0, line.id)
                    } words: {
                        EmptyView()
                    }
                }
                .margins(.all, 0).minSize(width: 0, height: 0)
                let view = rows[line.id]?.view ?? look.makeContentView()
                view.configuration = look
                if view.superview == nil { addSubview(view) }
                rows[line.id] = Row(look: line.look, view: view)
            }
            let here = Set(chips.map(\.id))
            for (id, row) in rows where !here.contains(id) {
                row.view.removeFromSuperview()
                rows[id] = nil
            }
            setNeedsLayout()
        }

        /// Tells the field how tall each line's chips are at this width.
        func makeRoom(at width: CGFloat) {
            field?.rooms = rows.mapValues { row in
                if let measured = row.measured, measured.width == width { return measured.height }
                let fitted = row.view.systemLayoutSizeFitting(
                    CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
                    verticalFittingPriority: .fittingSizeLevel)
                let height = fitted.height.rounded(.up)
                row.measured = (height, width)
                return height
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0 else { return }
            makeRoom(at: bounds.width)
            field?.frame = bounds
            placeRows()
            field?.showChipsNext()
        }

        private func placeRows() {
            for (id, row) in rows {
                let top = field?.chipsTop(id)
                row.view.isHidden = top == nil
                guard let top, let height = row.measured?.height else { continue }
                row.view.frame = CGRect(x: 0, y: top, width: bounds.width, height: height)
            }
        }
    }
}

final class NoteTextView: UITextView, UITextViewDelegate {
    let page: NotePageStore
    /// The keyboard came up for this field, or went.
    var typing: (_ up: Bool) -> Void = { _ in }
    /// The words were laid out again as you typed: the chips go with them.
    var laidOut: () -> Void = {}
    /// How tall the chips under each line are, by line id. The lines below make room.
    var rooms: [String: CGFloat] = [:] { didSet { if rooms != oldValue { makeRoom() } } }
    /// Each line that has its room, in order, and where its words end.
    private var ends: [(line: String, at: Int)] = []
    private var shownIn: UIFont?

    /// Between a line and the next, and between a line and its chips.
    private static let betweenLines: CGFloat = 10
    private static let overChips: CGFloat = 5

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
        let look: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor(NudgeColor.ink), .paragraphStyle: Self.style(after: 0),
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
        makeRoom()
    }

    private static func style(after: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = NoteLineFont.pageSpacing
        style.paragraphSpacing = after
        return style
    }

    /// Leaves room under each line for its chips. Only the look of the text changes, so the cursor and undo stay.
    private func makeRoom() {
        ends = []
        // A word half put together, as in Japanese, would be ended by this. Its line waits for the whole word.
        guard markedTextRange == nil || offered != nil else { return }
        let words = (text ?? "").components(separatedBy: "\n")
        let lines = page.lines
        guard words.count == lines.count else { return }
        var at = 0
        textStorage.beginEditing()
        for (place, line) in lines.enumerated() {
            let length = (words[place] as NSString).length
            let room = rooms[line.id].map { $0 + Self.overChips } ?? 0
            if place == lines.count - 1 {
                // Nothing follows the last line, so its room is the field's own.
                if textContainerInset.bottom != room { textContainerInset.bottom = room }
                space(NSRange(location: at, length: length), after: 0)
            } else {
                space(NSRange(location: at, length: length + 1), after: Self.betweenLines + room)
            }
            if room > 0 { ends.append((line.id, at + length)) }
            at += length + 1
        }
        textStorage.endEditing()
    }

    private func space(_ line: NSRange, after: CGFloat) {
        guard line.length > 0 else { return }
        var same = NSRange()
        let now = textStorage.attribute(
            .paragraphStyle, at: line.location, longestEffectiveRange: &same, in: line)
        if same == line, (now as? NSParagraphStyle)?.paragraphSpacing == after { return }
        textStorage.addAttribute(.paragraphStyle, value: Self.style(after: after), range: line)
    }

    /// Where a line's chips start; nil when it has no room for them.
    func chipsTop(_ line: String) -> CGFloat? {
        guard let end = ends.first(where: { $0.line == line }),
            let place = position(from: beginningOfDocument, offset: end.at)
        else { return nil }
        let foot = caretRect(for: place).maxY
        return foot.isFinite ? foot + Self.overChips : nil
    }

    /// The chips under the line you type on stay above the mic and Done with it, once iOS has moved to the cursor. When
    /// you've scrolled away to read, or there's no room for both, the page stays where it is.
    func showChipsNext() { Task { showChips() } }

    private func showChips() {
        guard isFirstResponder, let cursor = selectedTextRange, cursor.isEmpty,
            let scroll = sequence(first: superview, next: \.?.superview).lazy.compactMap({ $0 as? UIScrollView }).first,
            !scroll.isDragging, !scroll.isDecelerating
        else { return }
        let at = offset(from: beginningOfDocument, to: cursor.end)
        guard let line = ends.first(where: { $0.at >= at })?.line, let top = chipsTop(line), let room = rooms[line]
        else { return }
        let caret = caretRect(for: cursor.end)
        let both = convert(CGRect(x: 0, y: caret.minY, width: 1, height: top + room - caret.minY), to: scroll)
        let sight = scroll.bounds.inset(by: scroll.adjustedContentInset)
        guard both.height <= sight.height, sight.contains(convert(CGPoint(x: caret.minX, y: caret.midY), to: scroll))
        else { return }
        scroll.scrollRectToVisible(both, animated: false)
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

    func textViewDidChange(_ field: UITextView) {
        page.type(words)
        makeRoom()
        // iOS scrolls to the cursor before the page has grown around the words. With a new line still outside the field, it
        // would go to the top of the page until the next letter.
        frame.size.height = height(at: bounds.width)
        layoutIfNeeded()
        laidOut()
        showChipsNext()
    }
    func textViewDidBeginEditing(_ field: UITextView) { typing(true) }
    func textViewDidEndEditing(_ field: UITextView) { typing(false) }
}
