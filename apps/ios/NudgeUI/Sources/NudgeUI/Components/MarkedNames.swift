import SwiftUI

/// The friends' names in the box, marked: semibold on a soft tag (Tim, 2026-12-23; board "Exploring · mention a friend with
/// @", phone 5; specs/015-notes, "Picking a friend with @"). SwiftUI's text field gives all of its words one look, so this
/// view, laid behind it, finds the `UITextView` it draws with, makes the names semibold in there and draws their tags here.
struct MarkedNames: UIViewRepresentable {
    let text: String
    /// Where the names are, counted in UTF-16.
    let names: [NSRange]

    func makeUIView(context: Context) -> Tags { Tags() }

    func updateUIView(_ tags: Tags, context: Context) {
        let fonts = context.environment.fontResolutionContext
        let font = { NudgeFont.body(17, $0, relativeTo: .body).resolve(in: fonts).ctFont as UIFont }
        tags.look = .init(text: text, names: names, plain: font(.regular), marked: font(.semibold))
        tags.show()
        // The field may take these words after this view does.
        Task { tags.show() }
    }

    final class Tags: UIView, @MainActor NSTextStorageDelegate {
        struct Look: Equatable {
            var text = ""
            var names: [NSRange] = []
            var plain = UIFont.systemFont(ofSize: 17)
            var marked = UIFont.systemFont(ofSize: 17)
        }

        var look = Look()
        private weak var field: UITextView?
        private var scrolled: NSKeyValueObservation?
        private let shapes = CAShapeLayer()
        /// The field's own edges, and what a tag hangs over them: a name can start a line. Scrolled past them, it's cut there.
        private let edges = CALayer()

        /// Between a name and its tag's edge.
        private static let side: CGFloat = 6
        /// What the words around a name move over for its tag, on each side.
        private static let room: CGFloat = 6

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            layer.addSublayer(shapes)
            edges.backgroundColor = UIColor.black.cgColor
            layer.mask = edges
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (tags: Tags, _) in tags.show() }
        }

        required init?(coder: NSCoder) { fatalError("Not from a nib") }

        override func layoutSubviews() {
            super.layoutSubviews()
            show()
        }

        /// Marks the names, once the field has the words they're counted in.
        func show() {
            if field.map(isOver) != true {
                field?.textStorage.delegate = nil
                field = find()
                scrolled = nil
            }
            guard let field else { return }
            if scrolled == nil {
                field.textStorage.delegate = self
                scrolled = field.observe(\.contentOffset) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.draw() }
                }
            }
            guard !buildsALetter else {
                if field.text == look.text { draw() } else { shapes.path = nil }
                return
            }
            guard field.text == look.text else { return }
            field.textStorage.beginEditing()
            style(field.textStorage)
            field.textStorage.endEditing()
            field.layoutIfNeeded()
            draw()
        }

        /// The rest of a word that iOS offers in grey. It's marked text, as a letter the keyboard is still building is, but
        /// it starts at the cursor.
        private var offered: NSRange? {
            guard let field, let marked = field.markedTextRange, let cursor = field.selectedTextRange,
                field.compare(cursor.end, to: marked.start) == .orderedSame
            else { return nil }
            return NSRange(
                location: field.offset(from: field.beginningOfDocument, to: marked.start),
                length: field.offset(from: marked.start, to: marked.end))
        }

        /// While a keyboard builds a letter out of several keys, the words are its own, and the box may not have them yet.
        private var buildsALetter: Bool { field?.markedTextRange != nil && offered == nil }

        /// The field puts its one look back over all the words now and then, as when the cursor moves.
        func textStorage(
            _ words: NSTextStorage, willProcessEditing: NSTextStorage.EditActions, range: NSRange, changeInLength: Int
        ) {
            if words.string == look.text, !buildsALetter { style(words) }
        }

        /// The field takes some words later than this view does, as when a whole name is taken out: its tag goes then.
        func textStorage(
            _ words: NSTextStorage, didProcessEditing: NSTextStorage.EditActions, range: NSRange, changeInLength: Int
        ) {
            Task { show() }
        }

        /// Only what's different: each change lays the words out again. Words that aren't in a name, or no longer, get back
        /// the look the field gave them. What iOS offers keeps its own, grey.
        private func style(_ words: NSTextStorage) {
            let all = NSRange(location: 0, length: words.length)
            let names = look.names.filter { NSMaxRange($0) <= all.length }
            let wanted = NSMutableAttributedString(attributedString: words)
            words.enumerateAttribute(.font, in: all) { font, range, _ in
                if font as? UIFont == look.marked { wanted.addAttribute(.font, value: look.plain, range: range) }
            }
            wanted.removeAttribute(.kern, range: all)
            for name in names {
                wanted.addAttribute(.font, value: look.marked, range: name)
                wanted.addAttribute(.kern, value: Self.room, range: NSRange(location: NSMaxRange(name) - 1, length: 1))
                if name.location > 0 {
                    wanted.addAttribute(.kern, value: Self.room, range: NSRange(location: name.location - 1, length: 1))
                }
            }
            guard !wanted.isEqual(to: words) else { return }
            let offer = NSIntersectionRange(offered ?? NSRange(), all)
            for typed in [
                NSRange(location: 0, length: offer.location),
                NSRange(location: NSMaxRange(offer), length: all.length - NSMaxRange(offer)),
            ] {
                wanted.enumerateAttributes(in: typed) { attributes, range, _ in
                    words.setAttributes(attributes, range: range)
                }
            }
        }

        /// A tag behind each name; one on each line for a name that wraps.
        private func draw() {
            guard let field, field.text == look.text else { return }
            let path = CGMutablePath()
            for name in look.names {
                guard let start = field.position(from: field.beginningOfDocument, offset: name.location),
                    let end = field.position(from: start, offset: name.length),
                    let range = field.textRange(from: start, to: end)
                else { continue }
                for line in field.selectionRects(for: range) where line.rect.width > 0 {
                    // Half the room is in the name's own space already, but not in front of one that starts a line.
                    let before = line.rect.minX < 1 ? Self.side : Self.side - Self.room / 2
                    let after = line.containsEnd ? Self.side - Self.room / 2 : Self.side
                    var tag = convert(line.rect, from: field)
                    tag.origin.x -= before
                    tag.size.width += before + after
                    let corner = min(8, tag.height / 2)
                    path.addRoundedRect(in: tag, cornerWidth: corner, cornerHeight: corner)
                }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            edges.frame = convert(field.bounds, from: field).insetBy(dx: -Self.side, dy: -1)
            shapes.fillColor = UIColor(NudgeColor.noteTag).resolvedColor(with: traitCollection).cgColor
            shapes.path = path
            CATransaction.commit()
        }

        /// Laid over this view, as the box's own field is: a feedback card in the chat has one too.
        private func isOver(_ field: UITextView) -> Bool {
            field.window != nil && field.window == window && convert(field.bounds, from: field).intersects(bounds)
        }

        /// The nearest text view around this one: the field it's laid behind.
        private func find() -> UITextView? {
            var around = superview
            while let view = around {
                if let field = field(in: view) { return field }
                around = view.superview
            }
            return nil
        }

        private func field(in view: UIView) -> UITextView? {
            if let field = view as? UITextView { return isOver(field) ? field : nil }
            return view.subviews.lazy.compactMap(field(in:)).first
        }
    }
}

#Preview("Friends picked with @ in the box: one, over two lines, dark") {
    @Previewable @State var one = "Dinner with Sam Lee on Sunday"
    @Previewable @State var two = "Noah and Priya are back from Lisbon, so dinner at the new place with Sam Ortiz"
    @Previewable @FocusState var typing: Bool
    let boxes = VStack(spacing: NudgeSpace.l) {
        ActionBox(
            text: $one, listening: false, onSoftPage: true, typing: $typing, onSpeak: {}, onSend: {},
            names: [NSRange(location: 12, length: 7)])
        ActionBox(
            text: $two, listening: false, onSoftPage: true, typing: $typing, onSpeak: {}, onSend: {},
            names: [
                NSRange(location: 0, length: 4), NSRange(location: 9, length: 5), NSRange(location: 69, length: 9),
            ])
    }
    .padding(NudgeChrome.keyboardInset).frame(maxHeight: .infinity).nudgeSoftPage()
    VStack(spacing: 0) {
        boxes
        boxes.environment(\.colorScheme, .dark)
    }
}
