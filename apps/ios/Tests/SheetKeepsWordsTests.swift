import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// What you're doing in a sheet stays when the phone changes between light and dark. iOS also switches between the two
/// each time you leave an app, to take its pictures for the app switcher, so this covers coming back from Messages.
@MainActor struct SheetKeepsWordsTests {
    private final class Seen {
        var sheets: Set<UUID> = []
    }

    private struct Words: View {
        let seen: Seen
        /// Stands in for anything typed or opened inside a sheet: lost and made again if the sheet is.
        @State private var id = UUID()

        var body: some View { Text("Bring the ball").onAppear { seen.sheets.insert(id) } }
    }

    /// Break: words typed in a sheet gone after a look at another app.
    @Test func staysThroughLightAndDark() async throws {
        let seen = Seen()
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(
            rootView: Color.clear.nudgeSheet(isPresented: .constant(true)) { Words(seen: seen) })
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try #require(await eventually { seen.sheets.count == 1 })
        for style in [UIUserInterfaceStyle.dark, .light] {
            window.overrideUserInterfaceStyle = style
            window.rootViewController?.presentedViewController?.overrideUserInterfaceStyle = style
            try await Task.sleep(for: .milliseconds(500))
        }
        #expect(seen.sheets.count == 1)
    }
}
