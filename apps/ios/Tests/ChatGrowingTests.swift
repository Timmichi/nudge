import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// The chat grows out of the action bar, whose place on screen changes on every frame while the bar moves (a back swipe
/// slides it in with the page). Break: those places read in the body of the view the chat is on, as HomeView did, so
/// each frame of a back swipe rebuilt every tab's page (25 times per swipe back from a note, measured on the simulator).
@MainActor
struct ChatGrowingTests {
    final class Runs {
        var count = 0
        func add() { count += 1 }
    }

    /// Stands in for HomeView: counts how often its body runs.
    private struct Screen: View {
        let chrome: ChromeState
        let runs: Runs
        @State private var chatShown = false

        var body: some View {
            let _ = runs.add()
            Color.clear.chatGrowing(chrome: chrome, isPresented: $chatShown) { Text("Chat") }
        }
    }

    @Test func theBarMovingDoesntRebuildTheScreenUnderTheChat() async throws {
        let chrome = ChromeState()
        let runs = Runs()
        let host = UIHostingController(rootView: Screen(chrome: chrome, runs: runs))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(200))
        let before = runs.count
        #expect(before > 0, "The screen should have been drawn")

        for step in 1...10 {
            chrome.barFrame = CGRect(x: CGFloat(step) * 10, y: 700, width: 280, height: 50)
            chrome.boxFrame = CGRect(x: 8, y: CGFloat(step) * 20, width: 386, height: 120)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(runs.count == before, "The bar moving should leave the screen's body alone")
    }
}
