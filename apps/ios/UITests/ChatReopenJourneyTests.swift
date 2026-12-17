import XCTest

/// Tapping the action bar reopens today's chat where you left it (spec 010, "One running chat"). Run by hand with the
/// "Nudge Journeys" scheme against `pnpm dev`, like the other journeys. It never reaches the AI: the message waits on
/// the consent card, and Not now keeps it on the phone.
final class ChatReopenJourneyTests: XCTestCase {
    /// Tim, 2026-12-16: "Every time I close the chat, when I try to open it, it just opens the text bubble, and so I
    /// can't see the previous history of the chat." Break: the bar opening the bare box over a chat that has
    /// something in it, or the chat opening again after New chat.
    @MainActor
    func testTheActionBarReopensTodaysChat() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()

        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()
        app.typeText("Dinner with Noah Friday at 7")
        app.buttons["Send"].firstMatch.tap()

        // The first message asks for the OK first; Not now puts the words back and says so in the chat.
        let notNow = app.buttons["Not now"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 10), "The chat should open and ask for the OK")
        notNow.tap()
        let said = app.staticTexts["Nudge needs your OK before it reads messages. Your words are still here."]
        XCTAssertTrue(said.waitForExistence(timeout: 5), "The chat should say why it didn't send")
        app.buttons["Done"].tap()
        XCTAssertTrue(said.waitForNonExistence(timeout: 5), "Done should close the chat")

        bar.tap()
        XCTAssertTrue(said.waitForExistence(timeout: 5), "The bar should reopen the chat with what was in it")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The chat's box should be ready to type")
        attachScreenshot(named: "chat-reopened")

        // New chat and an empty box clear it: the bar is back to the bare box. (Words left in the chat's box would
        // reopen it, so they go first.)
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
        app.buttons["New chat"].tap()
        app.buttons["Done"].tap()
        bar.tap()
        XCTAssertFalse(app.buttons["New chat"].waitForExistence(timeout: 3), "An empty chat shouldn't reopen")
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "The bare box should open with the keyboard")
        attachScreenshot(named: "bare-box-after-new-chat")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
