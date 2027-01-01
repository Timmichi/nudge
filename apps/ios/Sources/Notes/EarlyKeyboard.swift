import UIKit

/// Brings the keyboard up with the tap on New note, so you can type while the page still grows (Tim, 2026-12-23). A field
/// on the page can't: called up once the page has set off, iOS shows the keyboard in one jump, and a page that grows with
/// the keyboard in it ignores every tap until it has grown. So the page's field starts out just above the screen, where
/// nobody sees it, and moves into the page once that has grown. It has the keyboard all along: a second field taking it
/// over would lose the key you're pressing.
@MainActor final class EarlyKeyboard: NSObject {
    private var field: NoteTextView?
    /// What waits for the keyboard to set off: the page opening.
    private var open: (() -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(goOn), name: UIResponder.keyboardWillShowNotification, object: nil)
    }

    /// Only for a blank page: a note with words opens to read, and a tap on them brings the keyboard.
    /// - Parameters:
    ///   - editing: Edit in a held note's menu: what's typed goes after its last word.
    ///   - open: opens the page. A keyboard that sets off while the page grows bends the page's shape, so the keyboard
    ///     goes first.
    func raise(for page: NotePageStore, editing: Bool = false, then open: @escaping () -> Void) {
        lower()
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard editing || page.lines.allSatisfy(\.isBlank), let window = scenes.compactMap(\.keyWindow).first else {
            return open()
        }
        let field = NoteTextView(page)
        field.accessibilityElementsHidden = true
        // Above the screen: hidden, it couldn't have the keyboard, and with no size its cursor still shows.
        field.frame = window.bounds.offsetBy(dx: 0, dy: -window.bounds.height)
        field.text = page.text
        field.goesOn = editing
        // A long note's cursor is so far down that it would blink over the list and the page.
        field.tintColor = .clear
        window.addSubview(field)
        self.field = field
        self.open = open
        // A phone with a keyboard of its own may show none.
        perform(#selector(goOn), with: nil, afterDelay: 0.8)
        field.becomeFirstResponder()
    }

    @objc private func goOn() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        let now = open
        open = nil
        now?()
    }

    /// The field you type in while this page grows.
    func field(for page: NotePageStore) -> NoteTextView? { field?.page === page ? field : nil }

    /// The page has grown and takes its field in.
    func give(to page: NotePageStore) -> NoteTextView? {
        guard let field = field(for: page) else { return nil }
        self.field = nil
        field.tintColor = nil
        return field
    }

    /// The page was left, or Nudge went to the background, before it had grown. One still closing leaves the next one's
    /// keyboard up.
    func lower(for left: NotePageStore) { if field?.page === left { lower() } }

    private func lower() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        open = nil
        // iOS may still correct the last word here.
        field?.resignFirstResponder()
        field?.removeFromSuperview()
        field = nil
    }
}
