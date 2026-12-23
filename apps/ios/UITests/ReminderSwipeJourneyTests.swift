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
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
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

    /// Tim, 2026-12-22: the pencil at the end of a row's quiet line opens its card, so a swipe that starts on it must
    /// only tick. Break: the swipe opening the card as well as, or instead of, ticking it.
    @MainActor
    func testASwipeOnThePencilOnlyTicksIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk\n")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder set"].waitForNonExistence(timeout: 10))
        button.tap()

        let pencil = app.buttons["Edit Buy milk"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "The row should have its pencil")
        swipeRight(from: pencil.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertFalse(
            app.buttons["Save reminder"].waitForExistence(timeout: 2), "A swipe on the pencil shouldn't open the card")
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The swipe should tick it")
    }

    /// Spec 012, point 4 (Tim, 2026-12-22): a ticked one moves under "Done · 1", folded; tapped, it shows,
    /// and a swipe right on it brings it back to do. Break: the ticked one leaving the tray, the count still counting
    /// it, or the swipe back doing nothing.
    @MainActor
    func testATickedOneWaitsUnderDoneAndASwipeBringsItBack() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk")
        app.buttons["Save reminder"].tap()
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let words = app.buttons["Buy milk"]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The tray should list it")
        swipeRight(from: words.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The count should leave it out")
        XCTAssertTrue(app.staticTexts["All done"].exists, "The tray should say they're all done")
        let section = app.buttons["Done, 1"]
        XCTAssertTrue(section.waitForExistence(timeout: 5), "It should wait under Done")
        // The Done pill names it too, for its 6 seconds; then the words are only the row's, folded away.
        XCTAssertTrue(app.staticTexts["Buy milk"].waitForNonExistence(timeout: 10), "Done should start folded")
        section.tap()
        let done = app.staticTexts["Buy milk"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Tapping Done should show it")

        swipeRight(from: done.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "The swipe should bring it back")
        XCTAssertTrue(app.buttons["Buy milk"].waitForExistence(timeout: 5), "It should be with the others again")
        XCTAssertFalse(app.buttons["Done, 1"].exists, "Done should be gone with nothing in it")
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
