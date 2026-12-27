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
        guard let field = early ?? holder.field else { return }
        if field.typed { field.showBelowNext() }
        field.typed = false
        guard typing != holder.typing else { return }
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
        private struct Row {
            let look: String
            let view: any UIView & UIContentView
        }

        private(set) var field: NoteTextView?
        /// By line id.
        private var rows: [String: Row] = [:]
        /// How tall a row is, by its look: in a long note many look the same, and measuring is slow.
        private var heights: [String: CGFloat] = [:]
        private var measuredAt: CGFloat = 0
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
            // Lines that slide up are still below its new end.
            field.clipsToBounds = false
            // Straight from the window, never removed in between, so it keeps the keyboard.
            insertSubview(field, at: 0)
            self.typing = field.isFirstResponder
            guard self.typing else { return }
            UIAccessibility.post(notification: .layoutChanged, argument: field)
            // What was pasted before may be longer than the screen.
            field.showBelowNext()
        }

        func show(_ chips: [NoteLineChips], in font: UIFont, act: @escaping (NoteLineAction, String) -> Void) {
            // Another text size: every row is measured again.
            if font != self.font { measuredAt = 0 }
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

        /// Tells the field how tall each line's chips are at this width. As a line's chips take more rows or fewer, the
        /// lines below slide.
        func makeRoom(at width: CGFloat) {
            let measuresAgain = width != measuredAt
            if measuresAgain { heights = [:] }
            measuredAt = width
            let rooms = rows.mapValues { row in
                if let height = heights[row.look] { return height }
                let fitted = row.view.systemLayoutSizeFitting(
                    CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
                    verticalFittingPriority: .fittingSizeLevel)
                let height = fitted.height.rounded(.up)
                heights[row.look] = height
                return height
            }
            field?.leave(rooms, sliding: !measuresAgain && !UIAccessibility.isReduceMotionEnabled)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0 else { return }
            makeRoom(at: bounds.width)
            field?.keepingThePage {
                field?.frame = bounds
                field?.layoutIfNeeded()
            }
            placeRows()
        }

        private func placeRows() {
            for (id, row) in rows {
                let top = field?.chipsTop(id)
                row.view.isHidden = top == nil
                guard let top, let height = heights[row.look] else { continue }
                row.view.frame = CGRect(x: 0, y: top, width: bounds.width, height: height)
            }
            field?.slide(rows.mapValues(\.view))
        }
    }
}

final class NoteTextView: UITextView, UITextViewDelegate {
    let page: NotePageStore
    /// The keyboard came up for this field, or went.
    var typing: (_ up: Bool) -> Void = { _ in }
    /// The words were laid out again as you typed: the chips go with them.
    var laidOut: () -> Void = {}
    /// How tall the chips under each line are, by line id. The lines below make room, and the page keeps the line you type
    /// on in sight.
    private(set) var rooms: [String: CGFloat] = [:]
    /// Where each line's words start, by line id.
    private var starts: [String: Int] = [:]
    /// How tall the words are at the width they were last measured at, until they or the rooms change.
    private var measured: CGSize?
    /// Lines on their way to a new place: when they set off, and how far from it, by line id.
    private var slides: [(start: CFTimeInterval, away: [String: CGFloat])] = []
    /// Where the words end of each line that has its room, by line id.
    private var ends: [String: Int] = [:]
    private var shownIn: UIFont?
    /// You typed or pasted, and the page hasn't made room for it yet.
    var typed = false
    /// Edit opened it, to go on after the last word: also after one that comes from another phone before you type.
    var goesOn = false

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
        NotificationCenter.default.addObserver(
            self, selector: #selector(showBelowNext), name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("Only made in code") }

    /// Shows words that weren't typed here: spoken, split into lines, cut at the limit or read from the server.
    func show(_ words: String, in font: UIFont) {
        // What's typed here comes back the same and is left alone: setting it again would let go of what you've selected.
        guard words != typedWords || font != shownIn else { return }
        shownIn = font
        let look: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor(NudgeColor.ink), .paragraphStyle: Self.style(after: 0),
        ]
        let at = selectedRange.location
        let shown = typedWords as NSString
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

    /// For words, or room for chips, that come by themselves. iOS puts the cursor at the end with new words, says it moved,
    /// and moves the page to it or to the top, also when only the field's height changes. That isn't you going there, so
    /// the page stays. The field has to be laid out in `change`: later, iOS would still move the page.
    func keepingThePage(_ change: () -> Void) {
        let page = scroll?.contentOffset
        delegate = nil
        change()
        delegate = self
        if let scroll, let page, scroll.contentOffset != page { scroll.contentOffset = page }
    }

    /// Leaves this much room under each line for its chips.
    /// - Parameter sliding: the lines below slide there. Never for a line that comes or goes: typing one stays at once.
    func leave(_ rooms: [String: CGFloat], sliding: Bool) {
        guard rooms != self.rooms else { return }
        let before = sliding && rooms.keys == self.rooms.keys ? self.rooms : nil
        self.rooms = rooms
        let follows = lineIsInSight
        keepingThePage {
            spaceLines()
            makeRoom(from: before)
        }
        if follows { showBelowNext() }
    }

    /// Has the words and these chips, by line id, slide to their places if their line is on its way. The words need it each
    /// time they're laid out: iOS draws them in new views then, so a letter typed meanwhile would put them there at once.
    func slide(_ chips: [String: UIView]) {
        slides.removeAll { CACurrentMediaTime() > $0.start + Self.slide().duration }
        guard !slides.isEmpty else { return }
        for (line, view) in chips { slide(view, with: line) }
        for part in parts(of: self) {
            let top = part.convert(part.bounds, to: self).minY
            guard let place = closestPosition(to: CGPoint(x: 0, y: top + 1)) else { continue }
            let at = offset(from: beginningOfDocument, to: place)
            let line = starts.filter { $0.value <= at }.max { $0.value < $1.value }
            if let line { slide(part, with: line.key) }
        }
    }

    private func slide(_ view: UIView, with line: String) {
        for slide in slides {
            let key = "slide \(slide.start)"
            guard let away = slide.away[line], view.layer.animation(forKey: key) == nil else { continue }
            let motion = Self.slide()
            motion.beginTime = view.layer.convertTime(slide.start, from: nil)
            motion.fromValue = away
            motion.toValue = 0
            view.layer.add(motion, forKey: key)
        }
    }

    /// `settle`, added to where a view is.
    private static func slide() -> CASpringAnimation {
        let slide = CASpringAnimation(perceptualDuration: NudgeMotion.settleTime, bounce: 0)
        slide.keyPath = "position.y"
        slide.isAdditive = true
        slide.duration = slide.settlingDuration
        return slide
    }

    /// The views with nothing in them: each line's words, and the cursor.
    private func parts(of view: UIView) -> [UIView] {
        view.subviews.flatMap { $0.subviews.isEmpty ? [$0] : parts(of: $0) }
    }

    private static func style(after: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = NoteLineFont.pageSpacing
        style.paragraphSpacing = after
        return style
    }

    /// Leaves room under each line for its chips. Only the look of the text changes, so the cursor and undo stay.
    private func spaceLines() {
        measured = nil
        (starts, ends) = ([:], [:])
        let words = (text ?? "").components(separatedBy: "\n")
        let lines = page.lines
        guard words.count == lines.count else { return }
        var at = 0
        textStorage.beginEditing()
        for (place, line) in lines.enumerated() {
            let length = (words[place] as NSString).length
            starts[line.id] = at
            var hasRoom = true
            let room = rooms[line.id].map { $0 + Self.overChips } ?? 0
            if place == lines.count - 1 {
                // Nothing follows the last line, so its room is the field's own.
                if textContainerInset.bottom != room { textContainerInset.bottom = room }
                space(NSRange(location: at, length: length), after: 0)
            } else {
                hasRoom = space(NSRange(location: at, length: length + 1), after: Self.betweenLines + room)
            }
            if room > 0, hasRoom { ends[line.id] = at + length }
            at += length + 1
        }
        textStorage.endEditing()
    }

    /// - Returns: the line has this much room after it, so its chips cover no words.
    @discardableResult private func space(_ line: NSRange, after: CGFloat) -> Bool {
        guard line.length > 0 else { return true }
        var same = NSRange()
        let now = textStorage.attribute(
            .paragraphStyle, at: line.location, longestEffectiveRange: &same, in: line)
        let has = (now as? NSParagraphStyle)?.paragraphSpacing == after
        if same == line, has { return true }
        // A word half put together, as in Japanese, would be ended by this. The room changes with the whole word.
        guard markedTextRange == nil || typedWords != text else { return has }
        textStorage.addAttribute(.paragraphStyle, value: Self.style(after: after), range: line)
        return true
    }

    /// Where a line's chips start; nil when it has no room for them.
    func chipsTop(_ line: String) -> CGFloat? {
        guard let end = ends[line], let place = position(from: beginningOfDocument, offset: end)
        else { return nil }
        let foot = caretRect(for: place).maxY
        return foot.isFinite ? foot + Self.overChips : nil
    }

    /// Where the chips under the line you type on end, while the cursor is on the last row of its words.
    private func chipsFoot(at cursor: UITextPosition) -> CGFloat? {
        let at = offset(from: beginningOfDocument, to: cursor)
        guard let line = ends.filter({ $0.value >= at }).min(by: { $0.value < $1.value }),
            let end = position(from: beginningOfDocument, offset: line.value),
            caretRect(for: end).minY <= caretRect(for: cursor).midY,
            let top = chipsTop(line.key), let room = rooms[line.key]
        else { return nil }
        return top + room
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

    /// How tall its words are at this width. Measured only once: iOS lays all the words out again after it measures them,
    /// in new views, and lines that slide would jump.
    func height(at width: CGFloat) -> CGFloat {
        if let measured, measured.width == width { return measured.height }
        let height = sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        measured = CGSize(width: width, height: height)
        return height
    }

    /// The page it's on; none while it waits above the screen.
    private var scroll: UIScrollView? {
        sequence(first: superview, next: \.?.superview).lazy.compactMap { $0 as? UIScrollView }.first
    }

    /// Grows around its words at once. iOS scrolls to the cursor before the page has done so, and says a cursor outside the
    /// field is at its top: the page would go there until the next letter.
    /// - Parameter before: the room each line's chips had, for the lines below to slide from there; nil to be there at once.
    private func makeRoom(from before: [String: CGFloat]? = nil) {
        // Above the screen it keeps its height: taller than the screen, its words would show over the page that's opening.
        guard scroll != nil else { return }
        frame.size.height = height(at: bounds.width)
        layoutIfNeeded()
        if let before {
            var away: [String: CGFloat] = [:]
            var grown: CGFloat = 0
            for line in page.lines.map(\.id) {
                if grown != 0 { away[line] = -grown }
                if ends[line] != nil, let was = before[line], let now = rooms[line] { grown += now - was }
            }
            slides.append((CACurrentMediaTime(), away))
        }
        laidOut()
    }

    /// Keeps the line you write on above the mic and Done, and its chips too when there's room for both.
    private func showBelow(animated: Bool) {
        guard isFirstResponder, let scroll, let cursor = selectedTextRange, cursor.isEmpty else { return }
        let line = caretRect(for: cursor.end)
        let room = scroll.bounds.inset(by: scroll.adjustedContentInset).height
        // iOS leaves 3 points under the cursor.
        var foot = line.maxY + 3
        if let chips = chipsFoot(at: cursor.end), chips - line.minY <= room { foot = chips }
        let shown = CGRect(x: 0, y: line.minY, width: 1, height: foot - line.minY)
        scroll.scrollRectToVisible(convert(shown, to: scroll), animated: animated)
    }

    /// Once the page has made room for the chips, or iOS has set off to the cursor: it does when the keyboard is up, and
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
        page.type(typedWords)
        // iOS also calls this when it only offers a word in grey.
        typed = page.text != before
        spaceLines()
        makeRoom()
        showBelow(animated: false)
    }
    func textViewDidChangeSelection(_ field: UITextView) {
        // A letter moves the cursor before its field has the new height: `textViewDidChange` follows.
        if typedWords == page.text { showBelow(animated: true) }
    }
    func textViewDidBeginEditing(_ field: UITextView) { typing(true) }
    func textViewDidEndEditing(_ field: UITextView) { typing(false) }
}
