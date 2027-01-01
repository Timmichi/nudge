import SwiftUI
import Testing

@testable import Nudge

/// A note's page in a window, over the tab it was opened from: for what only a page on screen does.
@MainActor final class NoteOnScreen {
    @Observable final class Opened {
        var page: NotePageStore?
        var phase = ScenePhase.active
    }

    private struct Screen: View {
        @Bindable var opened: Opened
        let notes: NoteListStore
        let friends: FriendsStore
        let chrome: ChromeState
        let keyboard: EarlyKeyboard

        var body: some View {
            NavigationStack {
                Color.clear.navigationDestination(item: $opened.page) { page in
                    NotePageView(
                        store: page, list: notes, friends: friends, photos: ContactPhotos(), speaking: nil,
                        chrome: chrome, keyboard: keyboard
                    )
                    .id(page.id)
                }
            }
            .environment(\.scenePhase, opened.phase)
        }
    }

    /// Gives a new note's field an empty keyboard of its own before the app brings it up. iOS's keyboard runs in a
    /// process of its own, and when iOS loses its link to that, as on GitHub's Macs, it takes the keyboard from the field.
    private final class Window: UIWindow {
        var keyboard: UIView?
        var fieldLeaves: (() -> Void)?

        override func didAddSubview(_ view: UIView) {
            super.didAddSubview(view)
            (view as? NoteTextView)?.inputView = keyboard
        }

        override func willRemoveSubview(_ view: UIView) {
            if view is NoteTextView { fieldLeaves?() }
            super.willRemoveSubview(view)
        }
    }

    let opened = Opened()
    let chrome = ChromeState()
    let keyboard = EarlyKeyboard()
    let server = FakeServer([.json(.ok, #"{"notes":[],"more":false}"#)])
    let notes: NoteListStore
    let window: UIWindow
    /// Runs as the page, now grown, takes in the field you type in. A test can't wait for a moment of the growing itself:
    /// all tests take turns on one thread, and on a busy Mac the page can grow between two turns.
    var pageTakesField: (() -> Void)? {
        didSet { (window as? Window)?.fieldLeaves = pageTakesField }
    }
    /// iOS has said the keyboard is up. It scrolls to the cursor then.
    private(set) var keyboardIsUp = false

    /// - Parameter keyboard: nil for iOS's own, for a test about the room it leaves.
    init(keyboard: UIView? = UIView()) async throws {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        notes = NoteListStore(api: api, account: UUID().uuidString, friends: { [] }, clock: ManualClock())
        let window = Window(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.keyboard = keyboard
        self.window = window
        window.rootViewController = UIHostingController(
            rootView: Screen(
                opened: opened, notes: notes, friends: FriendsStore(api: api), chrome: chrome, keyboard: self.keyboard))
        window.makeKeyAndVisible()
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardCameUp), name: UIResponder.keyboardDidShowNotification, object: nil)
        await notes.load()
        try await Task.sleep(for: .milliseconds(200))
    }

    @objc private func keyboardCameUp() { keyboardIsUp = true }

    /// The field on the page.
    var field: NoteTextView? { Self.field(in: window) }

    private static func field(in view: UIView) -> NoteTextView? {
        view as? NoteTextView ?? view.subviews.reduce(nil) { $0 ?? field(in: $1) }
    }

    /// The cursor is on the page's visible part, above the keyboard.
    var cursorIsInSight: Bool {
        guard let field, let cursor = field.selectedTextRange?.end else { return false }
        return isInSight(field.caretRect(for: cursor))
    }

    /// So is the end of the words.
    var endIsInSight: Bool {
        guard let field else { return false }
        return isInSight(field.caretRect(for: field.endOfDocument))
    }

    /// The chips under the last line, who it's about and its dates, are there too.
    var rowIsInSight: Bool {
        guard let field, let last = field.page.lines.last?.id, let top = field.chipsTop(last),
            let height = field.rooms[last], height >= 26
        else { return false }
        return isInSight(CGRect(x: 0, y: top, width: 1, height: height))
    }

    private func isInSight(_ part: CGRect) -> Bool {
        guard let field, let scroll else { return false }
        // Rounding: two sums of the same heights can end a hair apart.
        return scroll.bounds.inset(by: scroll.adjustedContentInset).insetBy(dx: 0, dy: -0.01)
            .contains(field.convert(part, to: scroll))
    }

    /// What scrolls the page. Not looked for from the field: as the page takes in the one you type in, it has none.
    var scroll: UIScrollView? {
        Self.pages(window.rootViewController)?.topViewController.flatMap { Self.scroll(in: $0.view) }
    }

    private static func scroll(in view: UIView) -> UIScrollView? {
        if view is NoteTextView { return nil }
        return view as? UIScrollView ?? view.subviews.reduce(nil) { $0 ?? scroll(in: $1) }
    }

    /// Opens a new note's page as the app does, with the keyboard first.
    func write(_ words: String = "") -> NotePageStore {
        let page = notes.newPage(words)
        keyboard.raise(for: page) { [opened] in opened.page = page }
        return page
    }

    /// The field with the keyboard.
    func typingIn(_ view: UIView? = nil) -> UIView? {
        let view = view ?? window
        return view.isFirstResponder ? view : view.subviews.reduce(nil) { $0 ?? typingIn($1) }
    }

    /// The page is still growing out of the button or its row, or shrinking back.
    var isMoving: Bool { Self.pages(window.rootViewController)?.transitionCoordinator != nil }

    /// So many pages are open over the tab, and none still grows or shrinks.
    func isStill(pages: Int) -> Bool {
        guard let stack = Self.pages(window.rootViewController) else { return false }
        return stack.viewControllers.count == pages + 1 && stack.transitionCoordinator == nil
    }

    /// What iOS does when you swipe back from the page: it goes without Done or back being tapped.
    func swipeBack() async throws {
        let pages = try await pageIn()
        pages.popViewController(animated: true)
        #expect(await eventually { opened.page == nil && pages.transitionCoordinator == nil })
    }

    /// What iOS tells the page when a swipe back turns round: it's going, then it's here again.
    func swipeBackAndTurnRound() async throws {
        let page = try #require(try await pageIn().topViewController)
        page.beginAppearanceTransition(false, animated: true)
        page.beginAppearanceTransition(true, animated: true)
        page.endAppearanceTransition()
    }

    /// The stack the page is in, once it has grown.
    private func pageIn() async throws -> UINavigationController {
        let pages = try #require(Self.pages(window.rootViewController), "The page should be in a navigation stack")
        #expect(await eventually { pages.viewControllers.count == 2 && pages.transitionCoordinator == nil })
        return pages
    }

    private static func pages(_ controller: UIViewController?) -> UINavigationController? {
        controller as? UINavigationController ?? controller?.children.reduce(nil) { $0 ?? pages($1) }
    }
}
