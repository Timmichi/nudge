import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// VoiceOver finds only what shows, and at the largest text size everything does show.
@MainActor struct HiddenFromVoiceOverTests {
    private let question = "Who do you want to keep up with?"

    // Break: `accessibilityHidden(false)` around Today while it shows, which brings back the words hidden inside it.
    @Test func theOpenTrayHidesTheWordsBehindIt() async throws {
        try await VoiceOver.onScreen(home) { view in
            _ = try await VoiceOver.find(question, in: view)
            #expect(try await VoiceOver.find("Reminders, 0 left", in: view).accessibilityActivate())
            let close = try await VoiceOver.find("Close", in: view)
            #expect(await eventually { !VoiceOver.read(in: view).contains(question) }, "Read behind the open tray")
            #expect(close.accessibilityActivate())
            _ = try await VoiceOver.find(question, in: view)
        }
    }

    // Break: the words or the day strip in the header's own stack instead of the scroll view. Too tall, they pushed the
    // menu under the clock and cut the words, and on an iPhone SE nothing showed under the strip.
    @Test(arguments: [nil, CGSize(width: 375, height: 667)])  // This phone, then an iPhone SE's screen.
    func theLargestTextLeavesTheMenuInReachAndTheWordsWhole(screen: CGSize?) async throws {
        let sentence =
            "Add a friend and Nudge tells you when it's time to catch up. Your first friend gives you 100 stars."
        func size(_ view: UIView) throws -> UIWindow {
            let window = try #require(view.window)
            if let screen { window.frame.size = screen }
            return window
        }
        // The same words on a page with room for all of them.
        var whole: [String: CGFloat] = [:]
        try await VoiceOver.onScreen(EmptyTodayView().frame(height: 3000).dynamicTypeSize(.accessibility5)) { view in
            _ = try size(view)
            for words in [question, sentence] {
                whole[words] = try await VoiceOver.find(words, in: view).accessibilityFrame.height
            }
        }
        try await VoiceOver.onScreen(home.dynamicTypeSize(.accessibility5)) { view in
            let window = try size(view)
            for words in [question, sentence] {
                let shown = try await VoiceOver.find(words, in: view)
                let height = try #require(whole[words])
                #expect(await eventually { shown.accessibilityFrame.height > height - 1 }, "Cut: \(words)")
            }
            let menu = try await VoiceOver.find("Menu", in: view)
            #expect(menu.accessibilityFrame.minY >= window.safeAreaInsets.top, "The menu is under the clock")
            #expect(menu.accessibilityActivate())
            _ = try await VoiceOver.find("Settings", in: view)
            #expect(try await VoiceOver.find("Close the menu", in: view).accessibilityActivate())

            let add = try await VoiceOver.find("Add a friend", in: view)
            let page = try #require(scrollViews(in: view).first { $0.contentSize.height > $0.bounds.height })
            page.contentOffset.y = page.contentSize.height - page.bounds.height
            let chip = try await VoiceOver.find("New promise", in: view)
            #expect(
                await eventually {
                    add.accessibilityFrame.minY >= menu.accessibilityFrame.maxY
                        && add.accessibilityFrame.maxY <= chip.accessibilityFrame.minY
                }, "Add a friend can't be scrolled clear of the bars")
            // Break: side padding around the button on Friends' empty page. That page is there too, hidden, and it made
            // every tab wider than an iPhone SE, with the scroll bar off the edge.
            let across = page.convert(page.bounds, to: window)
            #expect(across.minX >= 0 && across.maxX <= window.bounds.width, "The page is wider than the screen")
            #expect(add.accessibilityActivate())
            #expect(await eventually { window.rootViewController?.presentedViewController != nil })
        }
    }

    private func scrollViews(in view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
    }

    /// The whole home screen of someone with no friends yet: GET /v1/me, /v1/today and /v1/friends in one answer.
    private var home: some View {
        let json =
            #"{"id":"u1","timeZone":"Europe/Paris","agentConsent":false,"#
            + #""notifications":{"reviewOn":true,"reviewAt":"20:00","stillOpenOn":true,"stillOpenAt":"18:00","#
            + #""checkInWarningOn":true},"hasFriends":false,"groups":[],"rerollsPaused":false,"#
            + #""days":[{"date":"2026-12-08","name":"Tue","bubbles":[],"friends":[],"done":0,"total":0}],"#
            + #""stars":{"total":0,"week":0},"#
            + #""streak":{"days":0,"state":"going","monthRing":false,"wentUp":null,"lost":null},"toSettle":null}"#
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
            accessToken: { realToken })
        return HomeView(api: api, account: "voice-over-test", isTestUser: false, copySaved: { _ in nil }, signOut: {})
            .environment(PushNotifications())
    }
}
