import Foundation
import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// "Latest ⌄" (spec 010, "Back to the newest"; Tim, 2026-12-17).
struct LatestRuleTests {
    /// Scrolled up more than a screen it shows; in between it stays as it was; near the bottom it hides. Break: the
    /// pill showing a little way up (it would flicker over the chips), or never hiding at the bottom.
    @Test func showsPastAScreenAndHidesNearTheBottom() {
        var rule = LatestRule()
        rule.scrolled(fromBottom: 500, screen: 600)
        #expect(!rule.shown)
        rule.scrolled(fromBottom: 700, screen: 600)
        #expect(rule.shown)
        rule.scrolled(fromBottom: 300, screen: 600)
        #expect(rule.shown)
        rule.scrolled(fromBottom: 20, screen: 600)
        #expect(!rule.shown)
    }

    /// Nudge's lines that come while it shows are counted ("2 new"), and the count starts again at the bottom. Break:
    /// counting lines that came while you were at the bottom, or "2 new" staying after you went down.
    @Test func countsNewLinesWhileUpThere() {
        var rule = LatestRule()
        let atTheBottom = rule.arrived([Self.nudge])
        rule.scrolled(fromBottom: 900, screen: 600)
        let first = rule.arrived([Self.nudge])
        let second = rule.arrived([Self.nudge])
        #expect(atTheBottom && !first && !second)
        #expect(rule.newCount == 2)
        rule.scrolled(fromBottom: 0, screen: 600)
        #expect(rule.newCount == 0)
    }

    /// Your own message always takes the chat to the newest, even from far up. Break: sending while scrolled up and
    /// your message, "cooking" and the answer all landing out of sight (from /code-review).
    @Test func yourMessageTakesYouToTheNewest() {
        var rule = LatestRule()
        rule.scrolled(fromBottom: 900, screen: 600)
        let follows = rule.arrived([ChatItem(body: .you(text: "make it Sunday", answered: false, change: nil))])
        #expect(follows && !rule.shown)
    }

    /// Nudge's answer shows from its top, unless you're reading further up; the app's own line stays in sight at the end.
    /// Break: "Couldn't reach Nudge" after a Retry on a long reply left out of sight below it.
    @Test func theAppsOwnLineStaysInSight() {
        var rule = LatestRule()
        #expect(rule.followsAnswer(last: ChatItem(body: .nudge(line: "Sounds fun.", fromAI: true, turn: nil))))
        #expect(!rule.followsAnswer(last: ChatItem(body: .nudge(line: "No signal.", fromAI: false, turn: nil))))
        #expect(!rule.followsAnswer(last: ChatItem(body: .suggestions(["Remind me to call Mom"]))))
        rule.scrolled(fromBottom: 900, screen: 600)
        #expect(!rule.followsAnswer(last: ChatItem(body: .nudge(line: "Sounds fun.", fromAI: true, turn: nil))))
    }

    private static let nudge = ChatItem(body: .nudge(line: "Done.", fromAI: false, turn: nil))
}

/// Where the chat opens (spec 010, "The light open": it opens where you left off).
@MainActor struct ChatOpeningTests {
    /// A chat with earlier messages opens on your newest one, with "Earlier" over it. That exchange fills the screen, so
    /// it's the chat's end. Break: the chat opening on its oldest message.
    @Test func opensOnYourNewestMessage() async throws {
        let (window, _) = try Self.open([])
        defer { window.isHidden = true }
        #expect(await eventually { Self.chat(in: window).map { Self.end($0) > 100 } ?? false })
        let chat = try #require(Self.chat(in: window))
        #expect(
            await eventually { abs(chat.contentOffset.y - Self.end(chat)) < 2 },
            "At \(chat.contentOffset.y), its end is \(Self.end(chat))")
    }

    /// Words that grow the box while a card's tray is open (a spoken message, tidied) count once the tray closes. Break:
    /// the chat jumping by the difference as the next part opens.
    @Test func theBoxGrownUnderATrayIsReadAgain() async throws {
        let (window, store) = try Self.open([])
        defer { window.isHidden = true }
        #expect(await eventually { Self.chat(in: window).map { Self.end($0) > 100 } ?? false })
        let chat = try #require(Self.chat(in: window))
        let card = try #require(store.todays.last { if case .card(_, nil) = $0.body { true } else { false } }?.id)
        let empty = chat.adjustedContentInset.bottom
        store.startEditing(card, .day)
        try await Task.sleep(for: .milliseconds(300))
        store.draft = "Dinner\nwith\nNoah\nand Sam"
        try await Task.sleep(for: .milliseconds(300))
        store.leave()
        #expect(await eventually { chat.adjustedContentInset.bottom > empty + 20 }, "The box has four lines now")
        try await Task.sleep(for: .milliseconds(500))
        let four = chat.adjustedContentInset.bottom
        store.startEditing(card, .what)
        try await Task.sleep(for: .milliseconds(500))
        #expect(abs(chat.adjustedContentInset.bottom - four) < 1)
    }

    /// Asked for your OK, and after Allow, the chat shows only your message, with "Earlier" over it (spec 010, "After
    /// you send"). Break: your message dropping to the box while Nudge thinks, the last answer back above it.
    @Test func allowLeavesYourMessageAtTheTop() async throws {
        let (window, store) = try Self.open([.json(.ok, #"{"outcome":"no_consent"}"#)])
        defer { window.isHidden = true }
        #expect(await eventually { Self.chat(in: window).map { Self.end($0) > 100 } ?? false })
        let chat = try #require(Self.chat(in: window))
        await store.send("Dinner with Priya")
        #expect(store.waitingOnConsent != nil)
        try await Task.sleep(for: .milliseconds(600))
        #expect(await eventually { abs(chat.contentOffset.y - Self.end(chat)) < 2 }, "Asked")
        store.waitingOnConsent = nil
        try await Task.sleep(for: .milliseconds(600))
        #expect(await eventually { abs(chat.contentOffset.y - Self.end(chat)) < 2 }, "Allowed")
    }

    /// Clear chat with the keyboard up: the emptied chat goes to its top, where the ideas are. Break: the chat staying at
    /// the old one's place, past its own end, and showing nothing.
    @Test func clearedWithTheKeyboardUpItShowsItsTop() async throws {
        let (window, store) = try Self.open([])
        defer { window.isHidden = true }
        window.rootViewController?.additionalSafeAreaInsets.bottom = 336
        #expect(await eventually { Self.chat(in: window).map { Self.end($0) > 100 } ?? false })
        let chat = try #require(Self.chat(in: window))
        #expect(await eventually { abs(chat.contentOffset.y - Self.end(chat)) < 2 }, "It opens at its end")
        store.clear()
        try await Task.sleep(for: .milliseconds(600))
        let top = -chat.adjustedContentInset.top
        #expect(abs(chat.contentOffset.y - top) < 2, "At \(chat.contentOffset.y), its top is \(top)")
    }

    /// As the chat closes, its box and ＋ chips are gone at once (spec 010, "Opening and closing"). Break: "Tell Nudge
    /// anything…" twice, in Today's pill and in the chat's own box under it.
    @Test func theBoxGoesAtOnceAsTheChatCloses() async throws {
        let page = Page()
        let (window, _) = try Self.open([], in: page)
        defer { window.isHidden = true }
        window.overrideUserInterfaceStyle = .light
        try await Task.sleep(for: .milliseconds(600))
        #expect(try Self.darkestAtTheBox(window) < 150, "The box's words and its maroon mic show at first")
        page.closing = true
        try await Task.sleep(for: .milliseconds(400))
        #expect(try Self.darkestAtTheBox(window) > 220)
    }

    /// Whether the page the chat is on is closing.
    @Observable final class Page { var closing = false }

    private struct OnPage: View {
        let page: Page
        let chat: ChatSheet
        var body: some View { chat.environment(\.nudgePageClosing, page.closing) }
    }

    /// The darkest spot in the 90 points over the home bar, where the box is: 0 is black, 255 white.
    private static func darkestAtTheBox(_ window: UIWindow) throws -> UInt8 {
        let size = CGSize(width: window.bounds.width, height: 90)
        let up = window.bounds.height - window.safeAreaInsets.bottom - size.height
        let picture = UIGraphicsImageRenderer(size: size).image { _ in
            window.drawHierarchy(in: window.bounds.offsetBy(dx: 0, dy: -up), afterScreenUpdates: true)
        }
        let grey = try #require(
            CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        grey.draw(try #require(picture.cgImage), in: CGRect(origin: .zero, size: size))
        let spots = UnsafeRawBufferPointer(start: grey.data, count: grey.bytesPerRow * grey.height)
        return try #require((0..<grey.height).flatMap { spots[($0 * grey.bytesPerRow)...].prefix(grey.width) }.min())
    }

    /// The title stays on one line at the largest text (spec 010, "Changing a card by hand"). Break: "Nudg" with its "e"
    /// under it, which makes the header a line taller.
    @Test func theTitleIsOnOneLineAtTheLargestText() async throws {
        let (window, _) = try Self.open([], textSize: .accessibility5)
        defer { window.isHidden = true }
        #expect(await eventually { Self.chat(in: window).map { $0.adjustedContentInset.top > 100 } ?? false })
        let chat = try #require(Self.chat(in: window))
        try await Task.sleep(for: .milliseconds(300))
        let title = Text("Nudge").font(NudgeFont.barTitle).dynamicTypeSize(.accessibility5)
        let line = UIHostingController(rootView: title).sizeThatFits(in: CGSize(width: 1000, height: 1000)).height
        // The header, and the room the chat keeps under it.
        let header = chat.adjustedContentInset.top - window.safeAreaInsets.top - NudgeSpace.xxl
        #expect(header < 1.5 * line + NudgeSpace.l, "\(header) tall, a line is \(line)")
    }

    /// The chat on the sample, on screen.
    private static func open(
        _ answers: [FakeServer.Answer], in page: Page = Page(), textSize: DynamicTypeSize = .large
    ) throws -> (UIWindow, ChatStore) {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer(answers),
            accessToken: { realToken })
        let store = ChatStore(api: api, defaults: UserDefaults(suiteName: "chat-opening-\(UUID().uuidString)")!)
        store.showSample()
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: OnPage(
                page: page,
                chat: ChatSheet(
                    store: store, speaking: Speaking(api: api, listener: SpeakingTests.FakeListener()),
                    friends: FriendsStore(api: api), photos: ContactPhotos(), loadPlans: { [:] }, onPromise: {},
                    onReminder: {}, onNote: {}, openFriend: { _ in }, openPromise: { _ in },
                    close: {})
            )
            .dynamicTypeSize(textSize))
        window.makeKeyAndVisible()
        return (window, store)
    }

    /// How far down the chat scrolls.
    private static func end(_ chat: UIScrollView) -> CGFloat {
        chat.contentSize.height + chat.adjustedContentInset.bottom - chat.bounds.height
    }

    private static func chat(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.bounds.height > 300 { return scroll }
        return view.subviews.lazy.compactMap { chat(in: $0) }.first
    }
}
