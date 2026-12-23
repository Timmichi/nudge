import Foundation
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
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer([]),
            accessToken: { realToken })
        let store = ChatStore(api: api, defaults: UserDefaults(suiteName: "chat-opening-\(UUID().uuidString)")!)
        store.showSample()
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: ChatSheet(
                store: store, speaking: Speaking(api: api, listener: SpeakingTests.FakeListener()),
                friends: FriendsStore(api: api), photos: ContactPhotos(), loadPlans: { [:] }, onPromise: {},
                openFriend: { _ in }, close: {}))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(500))

        let chat = try #require(Self.chat(in: window))
        let end = chat.contentSize.height + chat.adjustedContentInset.bottom - chat.bounds.height
        #expect(end > 100, "The sample should be longer than the screen")
        #expect(abs(chat.contentOffset.y - end) < 2, "At \(chat.contentOffset.y), its end is \(end)")
    }

    private static func chat(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.bounds.height > 300 { return scroll }
        return view.subviews.lazy.compactMap { chat(in: $0) }.first
    }
}
