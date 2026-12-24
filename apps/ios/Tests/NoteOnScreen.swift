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
        override func didAddSubview(_ view: UIView) {
            super.didAddSubview(view)
            (view as? NoteTextView)?.inputView = UIView()
        }
    }

    let opened = Opened()
    let chrome = ChromeState()
    let keyboard = EarlyKeyboard()
    let server = FakeServer([.json(.ok, #"{"notes":[],"more":false}"#)])
    let notes: NoteListStore
    let window: UIWindow
    /// iOS has said the keyboard is up. It scrolls to the cursor then.
    private(set) var keyboardIsUp = false

    init() async throws {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        notes = NoteListStore(api: api, account: UUID().uuidString, friends: { [] }, clock: ManualClock())
        window = Window(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.rootViewController = UIHostingController(
            rootView: Screen(
                opened: opened, notes: notes, friends: FriendsStore(api: api), chrome: chrome, keyboard: keyboard))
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
        guard let field, let cursor = field.selectedTextRange?.end,
            let page = sequence(first: field.superview, next: \.?.superview).lazy.compactMap({ $0 as? UIScrollView })
                .first
        else { return false }
        return page.bounds.inset(by: page.adjustedContentInset).contains(
            field.convert(field.caretRect(for: cursor), to: page))
    }

    /// So many points under the line the cursor is on are on the page's visible part too.
    func isInSight(under points: CGFloat) -> Bool {
        guard let field, let cursor = field.selectedTextRange?.end,
            let page = sequence(first: field.superview, next: \.?.superview).lazy.compactMap({ $0 as? UIScrollView })
                .first
        else { return false }
        let foot = field.caretRect(for: cursor).maxY + points
        return field.convert(CGPoint(x: 0, y: foot), to: page).y
            <= page.bounds.inset(by: page.adjustedContentInset).maxY + 0.5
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
