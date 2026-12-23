import Testing
import UIKit

@testable import Nudge

/// Settings › Staging's "Copy sign-in for the chat inspector" (Tim, 2026-12-20: option A). Tests build in Debug, where
/// the app has the row (NUDGE_TEST_ERROR_BUTTON is the app target's condition, not this target's).
@MainActor
struct InspectorSignInTests {
    // The token goes on the clipboard as text, marked so Mac clipboard managers don't keep it, and the row says to
    // paste it and how long it works (a token Supabase made 50 minutes from now). Break: copying nothing, the marks
    // dropped so a clipboard history keeps a live token, or "Copied" while the clipboard is empty.
    @Test func copiesYourTokenAndSaysWhereToPasteIt() async throws {
        let board = try #require(UIPasteboard(name: UIPasteboard.Name("inspector-\(UUID())"), create: true))
        // The real time, in whole seconds: iOS drops clipboard items whose expiry has passed, so a fixed date stops working.
        let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded())
        let said = await InspectorSignIn.copy(
            { ("eyJ.your.token", now.addingTimeInterval(50 * 60)) }, to: board, now: now)
        #expect(board.string == "eyJ.your.token")
        #expect(board.contains(pasteboardTypes: ["org.nspasteboard.ConcealedType"]))
        #expect(board.contains(pasteboardTypes: ["org.nspasteboard.TransientType"]))
        #expect(said == "Copied. Paste it in the inspector on your Mac within a minute. It works for 50 minutes.")
    }

    // Offline, or a refresh Supabase refuses: nothing is copied and the row says so. Break: "Copied" over an old
    // clipboard, so Tim pastes something else into the inspector.
    @Test func saysSoWhenItCouldNotGetYourSignIn() async throws {
        let board = try #require(UIPasteboard(name: UIPasteboard.Name("inspector-\(UUID())"), create: true))
        board.string = "something else"
        struct Offline: Error {}
        let said = await InspectorSignIn.copy({ throw Offline() }, to: board)
        #expect(board.string == "something else")
        #expect(said == "Couldn't copy your sign-in. Check you're online, then try again.")
    }
}
