import Testing
import UIKit

@testable import Nudge

/// Settings › Staging's "Copy sign-in for the chat inspector" (Tim, 2026-12-20: option A). Tests build in Debug, where
/// the app has the row (NUDGE_TEST_ERROR_BUTTON is the app target's condition, not this target's).
@MainActor
struct InspectorSignInTests {
    // The token goes on the clipboard as text and the row says to paste it. Break: copying nothing, or the row
    // saying "Copied" while the clipboard is empty.
    @Test func copiesYourTokenAndSaysWhereToPasteIt() async {
        let board = try! #require(UIPasteboard(name: UIPasteboard.Name("inspector-\(UUID())"), create: true))
        let said = await InspectorSignIn.copy({ "eyJ.your.token" }, to: board)
        #expect(board.string == "eyJ.your.token")
        #expect(said == "Copied. Paste it in the inspector on your Mac. It lasts 1 hour.")
    }

    // Offline, or a refresh Supabase refuses: nothing is copied and the row says so. Break: "Copied" over an old
    // clipboard, so Tim pastes something else into the inspector.
    @Test func saysSoWhenItCouldNotGetYourSignIn() async {
        let board = try! #require(UIPasteboard(name: UIPasteboard.Name("inspector-\(UUID())"), create: true))
        board.string = "something else"
        struct Offline: Error {}
        let said = await InspectorSignIn.copy({ throw Offline() }, to: board)
        #expect(board.string == "something else")
        #expect(said == "Couldn't copy your sign-in. Check you're online, then try again.")
    }
}
