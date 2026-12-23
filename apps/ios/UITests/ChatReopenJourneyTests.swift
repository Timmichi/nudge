import XCTest

/// Tapping the action bar reopens today's chat where you left it (spec 010, "One running chat"). Run by hand with the
/// "Nudge Journeys" scheme against `pnpm dev`, like the other journeys. It never reaches the AI: the message waits on
/// the consent card, and Not now keeps it on the phone.
final class ChatReopenJourneyTests: XCTestCase {
    /// Tim, 2026-12-16: "Every time I close the chat, when I try to open it, it just opens the text bubble, and so I
    /// can't see the previous history of the chat." Break: the bar opening the bare box over a chat that has
    /// something in it, or the chat opening again after Clear chat.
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

        // Clear chat and an empty box clear it: the bar is back to the bare box. (Words left in the chat's box would
        // reopen it, so they go first.)
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
        clearChat(app)
        XCTAssertTrue(said.waitForNonExistence(timeout: 5), "Clear chat should empty the chat")
        app.buttons["Done"].tap()
        bar.tap()
        XCTAssertFalse(app.buttons["More"].waitForExistence(timeout: 3), "An empty chat shouldn't reopen")
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "The bare box should open with the keyboard")
        attachScreenshot(named: "bare-box-after-clear-chat")
    }

    /// Tim, 2026-12-18: "Please fix the animation for the chat it should be a smooth transition opening up from the
    /// small one to the big one." Sending grows the box into the chat: the keyboard stays up the whole way, Nudge's
    /// answer shows above it, and the chat's box has the keyboard. Break: the box and its keyboard closing before the chat
    /// opens (the keyboard goes down and comes back), or the chat opening without the keyboard. Then a drag down from
    /// the empty middle of its header closes it, as a sheet's top would (spec 010, "Opening and closing"). Break: only
    /// the title and buttons taking the drag.
    @MainActor
    func testSendingGrowsTheBoxIntoTheChatWithTheKeyboardUp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")

        // The first send asks for the OK, which puts the keyboard away on purpose. Allow it once (the local API has no
        // AI key, so Nudge can't answer), and clear the chat, so the bar opens the bare box again.
        type("Dinner with Noah Friday at 7", in: app, from: bar)
        app.buttons["Send"].firstMatch.tap()
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The first send should ask for the OK")
        allow.tap()
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 10), "After Allow the chat can be cleared")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Nudge can't answer right now"))
                .firstMatch.waitForExistence(timeout: 10), "With no AI here, the chat should say Nudge can't answer")
        // The words come back in the chat's box; it's emptied first, since words left in it would reopen the chat.
        // Tapped at its end, so the cursor is after the words.
        app.textFields.matching(NSPredicate(format: "value BEGINSWITH %@", "Dinner with Noah")).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
        clearChat(app)
        app.buttons["Done"].tap()

        let keyboard = type("Lunch with Sam on Sunday", in: app, from: bar)
        app.buttons["Send"].firstMatch.tap()
        // Through the opening, the keyboard never leaves.
        let opened = Date.now.addingTimeInterval(1.5)
        while Date.now < opened {
            XCTAssertTrue(keyboard.exists, "The keyboard should stay up while the chat opens")
        }

        // With no AI here Nudge can't answer: its line shows above the keyboard, and the words wait in the chat's box,
        // which has the keyboard.
        let answer = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Nudge can't answer right now")
        )
        .firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "The chat should open and answer")
        XCTAssertTrue(answer.isHittable, "The answer should show on screen")
        XCTAssertLessThan(answer.frame.maxY, keyboard.frame.minY, "The answer should show above the keyboard")
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch
        XCTAssertEqual(focused.value as? String, "Lunch with Sam on Sunday", "The chat's box should have the keyboard")
        attachScreenshot(named: "chat-opened-from-the-box")

        let title = app.staticTexts["Nudge"].firstMatch
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: title.frame.midY))
        header.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
        XCTAssertTrue(
            app.buttons["Done"].waitForNonExistence(timeout: 5), "A drag down from the top should close the chat")
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Today's action bar should be back")
    }

    /// Taps the action bar and types `words` in the box; answers the keyboard once it's back up. (Typing from the test
    /// hides the on-screen keyboard for a moment.)
    @MainActor
    @discardableResult
    private func type(_ words: String, in app: XCUIApplication, from bar: XCUIElement) -> XCUIElement {
        bar.tap()
        app.typeText(words)
        let keyboard = app.keyboards.firstMatch
        let back = Date.now.addingTimeInterval(5)
        while !(keyboard.exists && keyboard.isHittable) && Date.now < back { usleep(100_000) }
        XCTAssertTrue(keyboard.isHittable, "The box should have the keyboard before sending")
        return keyboard
    }

    /// ⋯, Clear chat, then Clear chat again on iOS's confirm.
    @MainActor
    private func clearChat(_ app: XCUIApplication) {
        app.buttons["More"].tap()
        let item = app.buttons["Clear chat"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "The menu should have Clear chat")
        item.tap()
        XCTAssertTrue(
            app.staticTexts["Deletes every message on this phone. What you saved stays."].waitForExistence(timeout: 5),
            "Clear chat should ask first")
        let confirm = app.buttons.matching(identifier: "Clear chat")
        confirm.element(boundBy: confirm.count - 1).tap()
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
