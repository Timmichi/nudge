import XCTest

/// The chat's days (spec 010, "History", task A5). Run by hand with the "Nudge Journeys" scheme against `pnpm dev`
/// with an AI key (or a stand-in for it): it waits for Nudge's answer. `-sample-history` puts yesterday's chat on the
/// phone: a saved promise and a reminder not saved.
final class ChatHistoryJourneyTests: XCTestCase {
    /// Yesterday stays above today's divider, its cards one line each; the "Not saved" line puts its words back in the
    /// box with the keyboard up, the saved one opens its card. Then Clear chat asks first and empties it. Break:
    /// yesterday gone at 3 AM, yesterday's cards whole (they could be saved again), a tapped line sending or doing
    /// nothing, or Clear chat with no confirm.
    @MainActor
    func testYesterdayStaysAsOneLineCards() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat", "-sample-history"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")

        // Yesterday's chat doesn't count for the hour: the bar opens the box alone.
        bar.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The box should open with the keyboard")
        XCTAssertFalse(app.buttons["Done"].exists, "No chat until you send")
        app.typeText("Dinner with Noah Friday at 7")
        app.buttons["Send"].firstMatch.tap()
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The first send asks for the OK")
        allow.tap()
        let earlier = app.buttons["Earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 15), "Earlier should sit over today's exchange")
        attachScreenshot(named: "history-today")

        earlier.tap()
        let fresh = app.staticTexts["Nudge starts fresh each day. It still has what you saved and What Nudge knows."]
        XCTAssertTrue(fresh.waitForExistence(timeout: 5), "Today's divider has its line")
        let notSaved = app.buttons["Not saved, Reminder · Get Priya a card"]
        let promised = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Promised, Dinner with Priya · ")
        ).firstMatch
        XCTAssertTrue(notSaved.waitForExistence(timeout: 3), "Yesterday's reminder shows as one line")
        XCTAssertTrue(promised.waitForExistence(timeout: 3), "Yesterday's promise shows as one line")
        XCTAssertFalse(app.buttons["Remind me"].exists, "Yesterday's cards can't be saved again")
        attachScreenshot(named: "history-yesterday")

        notSaved.tap()
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 3), "The box should be ready to type in")
        XCTAssertEqual(box.value as? String, "Get Priya a card", "Not saved puts its words back in the box")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "The box should have the keyboard")
        XCTAssertFalse(app.buttons["Allow"].exists, "Nothing is sent")
        attachScreenshot(named: "history-words-back")

        promised.tap()
        XCTAssertTrue(promised.waitForNonExistence(timeout: 3), "The saved line opens its card")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Promised")).firstMatch.exists,
            "The opened card shows it was promised")
        attachScreenshot(named: "history-opened-card")

        app.buttons["More"].tap()
        app.buttons["What Nudge knows"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["About you"].waitForExistence(timeout: 10)
                || app.staticTexts["Nothing here yet. Nudge learns from your notes."].exists,
            "The page opens over the chat")
        attachScreenshot(named: "knows-page")
        app.buttons["Done"].firstMatch.tap()

        // Clear chat asks first, then empties the chat; what was saved stays (it's on the server).
        app.buttons["More"].tap()
        app.buttons["Clear chat"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Deletes every message on this phone. What you saved stays."].waitForExistence(timeout: 5),
            "Clear chat should ask first")
        attachScreenshot(named: "history-clear-confirm")
        let confirm = app.buttons.matching(identifier: "Clear chat")
        confirm.element(boundBy: confirm.count - 1).tap()
        XCTAssertTrue(notSaved.waitForNonExistence(timeout: 5), "Clear chat empties the chat")
        XCTAssertFalse(app.buttons["New chat"].exists, "No New chat")
        XCTAssertTrue(
            app.buttons["Go to the newest"].waitForNonExistence(timeout: 3), "An empty chat has nothing further down")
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
