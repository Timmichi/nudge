import XCTest

/// Spec 012 (Tim, 2026-12-22): a swipe never opens anything. Once a row starts sliding, the taps under the finger are
/// cancelled, so a swipe that starts on the words or on the details mark only ticks the reminder.
final class ReminderSwipeJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Break: a swipe that starts on the words putting them in a field with the keyboard, or one that starts on the
    /// details mark opening the bubble, as well as or instead of ticking it.
    @MainActor
    func testASwipeOnTheWordsOrTheDetailsMarkOnlyTicksIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Read the book")
        app.buttons["+ Details"].tap()
        app.typeText("Chapter 3")
        app.buttons["Save reminder"].tap()
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "It should be saved")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk\n")
        let button = app.buttons["Reminders, 2 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count both")
        XCTAssertTrue(app.staticTexts["Reminder set"].waitForNonExistence(timeout: 10))
        button.tap()

        let words = app.buttons["Buy milk"]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The tray should list it")
        swipeRight(from: words.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertFalse(
            app.textFields.matching(NSPredicate(format: "value == %@", "Buy milk")).firstMatch
                .waitForExistence(timeout: 2), "A swipe on the words shouldn't open them to change")
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "The swipe should tick it")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A swipe on the words shouldn't give the keyboard")

        let mark = app.buttons["Details"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "The other row should show its details mark")
        swipeRight(from: mark.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertFalse(
            app.buttons["Close the details"].waitForExistence(timeout: 2),
            "A swipe on the mark shouldn't open the bubble")
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The swipe should tick it")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A swipe on the mark shouldn't give the keyboard")
    }

    /// A reminder whose ping is still to come asks first (spec 012): Mark it done.
    @MainActor
    private func markItDone(_ app: XCUIApplication) {
        let done = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mark it done'")).firstMatch
        if done.waitForExistence(timeout: 3) { done.tap() }
    }

    /// A finger's swipe: down, a short hold, then right well past the tick line.
    @MainActor
    private func swipeRight(from start: XCUICoordinate) {
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 0)))
    }
}
