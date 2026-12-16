import XCTest

/// A promise's own sheet (board "Exploring · one-tap promise and the promise sheet", frames E, F and G), through the
/// real app against `pnpm dev`, run by hand with the "Nudge Journeys" scheme like the other journeys.
final class PromiseSheetJourneyTests: XCTestCase {
    /// Break: the sheet, or New promise's, opening at full height with everything on it, the day, time and Counts as
    /// rows missing from its card, its buttons moving through Pick a day, the answers staying under the thumb while the
    /// time is changed, or a swipe up not showing the details and who's on it.
    @MainActor
    func testAPromisesSheetOpensShortAndSwipesUpForTheRest() throws {
        let app = try launchWithJeun()
        // Tim's steps: Friends → Jeun → Make a promise, "Basketball" today; then Today, and tap the bubble.
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let what = app.textFields["What will you do?"]
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        sleep(1)
        attachScreenshot(named: "new-promise")
        // New promise is the same glass: What, then the card; Details and who wait for a swipe up.
        XCTAssertTrue(app.buttons["promise-day"].isHittable, "New promise's day row should be in the card")
        XCTAssertTrue(app.buttons["Add a time"].isHittable, "New promise's time row should be in the card")
        XCTAssertTrue(app.buttons["Counts as Meet up"].isHittable, "New promise's Counts as should be in the card")
        XCTAssertFalse(app.staticTexts["Details"].exists, "New promise's Details should wait for a swipe up")

        // Pick a day and back (picking today again): the sheet is never shorter than Pick a day made it.
        app.buttons["promise-day"].tap()
        let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pick '")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "Change should open Pick a day")
        sleep(1)
        let pickTop = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Pick a day'")).firstMatch.frame
        pick.tap()
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Pick should go back to New promise")
        sleep(1)
        let newTop = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'New promise'")).firstMatch.frame
        XCTAssertLessThanOrEqual(newTop.minY, pickTop.minY + 1, "The sheet shouldn't shrink back after Pick a day")

        what.tap()
        what.typeText("Basketball")
        app.buttons["keyboard-done"].tap()
        app.buttons["Promise it"].tap()
        // The tab at the bottom (the day strip has a "Today" too).
        let tabs = app.buttons.matching(identifier: "Today").allElementsBoundByIndex.filter(\.isHittable)
        try XCTUnwrap(tabs.max { $0.frame.minY < $1.frame.minY }, "The Today tab should show").tap()
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Basketball'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "The promise should be on Today")
        bubble.tap()

        // Frame E: the words as the title, then one card with the day (locked today), the time and Counts as.
        let title = app.textFields["sheet-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet")
        sleep(2)
        attachScreenshot(named: "opened")
        XCTAssertEqual(title.value as? String, "Basketball")
        let day = app.buttons["promise-day"]
        XCTAssertEqual(day.label, "Today")
        XCTAssertEqual(day.value as? String, "Locked on its day")
        XCTAssertTrue(app.buttons["Add a time"].isHittable, "The time row should be in the card")
        XCTAssertTrue(app.buttons["Counts as Meet up"].isHittable, "Counts as should be in the card")
        XCTAssertFalse(app.staticTexts["Details"].exists, "Details should wait for a swipe up")
        let shown = app.buttons["Already showed up"]
        XCTAssertTrue(shown.isHittable)
        let start = shown.frame

        // Frame G: turning the time puts Save and Cancel in the answers' place, and the wheel above them.
        app.buttons["Add a time"].tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Opening the time should swap in Save")
        sleep(1)
        attachScreenshot(named: "time-open")
        XCTAssertFalse(shown.exists, "Already showed up shouldn't be under the thumb while the time is changed")
        XCTAssertTrue(app.buttons["Cancel"].isHittable)
        XCTAssertEqual(save.frame.minY, start.minY, accuracy: 3, "Save should take Already showed up's place")
        XCTAssertLessThanOrEqual(
            app.datePickers.firstMatch.frame.maxY, save.frame.minY, "The wheel should show whole above the buttons")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(shown.waitForExistence(timeout: 5), "Cancel should bring the answers back")

        // Frame F: a swipe up shows Details and who's on it.
        let grabber = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
        grabber.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(app.staticTexts["Details"].waitForExistence(timeout: 5), "Swiping up should show Details")
        sleep(1)
        attachScreenshot(named: "swiped-up")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].isHittable, "Who should show")
        XCTAssertTrue(app.buttons["Add a friend"].isHittable)
    }

    private func launchWithJeun() throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        // The empty Today's Add a friend: the one on screen (another can sit off it, behind the frame).
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        try XCTUnwrap(onScreen, "Should land on Today, with Add a friend").tap()
        app.textFields["First name"].typeText("Jeun\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jeun"].tap()
        XCTAssertTrue(app.buttons["Jeun"].waitForExistence(timeout: 10), "Jeun should be in the list")
        return app
    }

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
