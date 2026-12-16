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
        // New promise's title says "What will you do?" until typed in; tapping it gives its field the keyboard.
        let what = app.descendants(matching: .any)["title-words"]
        let field = app.descendants(matching: .any)["sheet-title-field"]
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
        field.typeText("Basketball")
        app.buttons["keyboard-strip-hide"].tap()
        app.buttons["Promise it"].tap()
        XCTAssertTrue(waitUntil { !app.buttons["Promise it"].exists }, "Promise it should make it and close")
        // The tab at the bottom (the day strip has a "Today" too).
        let tabs = app.buttons.matching(identifier: "Today").allElementsBoundByIndex.filter(\.isHittable)
        try XCTUnwrap(tabs.max { $0.frame.minY < $1.frame.minY }, "The Today tab should show").tap()
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Basketball'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "The promise should be on Today")
        bubble.tap()

        // Frame E: the words as the title, then one card with the day (locked today), the time and Counts as.
        let title = app.descendants(matching: .any)["title-words"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet")
        sleep(2)
        attachScreenshot(named: "opened")
        XCTAssertEqual(title.label, "Basketball")
        XCTAssertTrue(app.buttons["title-pencil"].isHittable, "The pencil should show after the words")
        let day = app.buttons["promise-day"]
        XCTAssertEqual(day.label, "Today")
        XCTAssertEqual(day.value as? String, "Locked on its day")
        XCTAssertTrue(app.buttons["Add a time"].isHittable, "The time row should be in the card")
        XCTAssertTrue(app.buttons["Counts as Meet up"].isHittable, "Counts as should be in the card")
        XCTAssertFalse(app.staticTexts["Details"].exists, "Details should wait for a swipe up")
        let shown = app.buttons["Already showed up"]
        XCTAssertTrue(shown.isHittable)
        let start = shown.frame

        // Edit in place (Tim, 2026-12-16): turning the time saves it by itself, "Saved · Undo" on the top line, and
        // the answers stay where they are, under the wheel; Undo puts it back.
        app.buttons["Add a time"].tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "Add a time should open the wheel")
        XCTAssertFalse(app.buttons["Save"].exists, "Edit in place has no Save")
        wheel.adjust(toPickerWheelValue: "7")
        let undo = app.buttons["saved-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "The time should save by itself, with Undo")
        sleep(1)
        attachScreenshot(named: "time-saved")
        XCTAssertTrue(shown.isHittable, "Already showed up should stay while the time is changed")
        XCTAssertEqual(shown.frame.minY, start.minY, accuracy: 3, "Already showed up shouldn't move")
        XCTAssertLessThanOrEqual(
            app.datePickers.firstMatch.frame.maxY, shown.frame.minY, "The wheel should show whole above the buttons")
        let picked = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '7 PM'")).firstMatch
        XCTAssertTrue(picked.exists, "The time row should say the time picked")
        undo.tap()
        XCTAssertTrue(waitUntil { !picked.exists }, "Undo should put the time back")
        XCTAssertTrue(app.buttons["Add a time"].waitForExistence(timeout: 5), "Undo should leave no time")

        // Frame F: a swipe up shows Details and who's on it.
        let grabber = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
        grabber.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(app.staticTexts["Details"].waitForExistence(timeout: 5), "Swiping up should show Details")
        sleep(1)
        attachScreenshot(named: "swiped-up")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].isHittable, "Who should show")
        XCTAssertTrue(app.buttons["Add a friend"].isHittable)

        // A new sheet in the same place opens at its own height: New promise, swiped up to full height, then "Open it"
        // on the Basketball already on today opens that promise short again.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")

        // Words typed in Details save once the keyboard goes, even as the sheet closes: opened again, they're there.
        bubble.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet again")
        sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        let details = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Optional'"))
            .firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5), "Swiping up should show Details")
        details.tap()
        details.typeText("Bring the ball")
        app.buttons["keyboard-strip-hide"].tap()
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")
        sleep(2)
        bubble.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet again")
        sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Bring the ball'")).firstMatch
                .waitForExistence(timeout: 5), "What was typed in Details should have saved")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")
        let friendsTabs = app.buttons.matching(identifier: "Friends").allElementsBoundByIndex.filter(\.isHittable)
        try XCTUnwrap(friendsTabs.max { $0.frame.minY < $1.frame.minY }, "The Friends tab should show").tap()
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        what.tap()
        field.typeText("Basketball")
        app.buttons["keyboard-strip-hide"].tap()
        sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: what.frame.minY - 80))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(app.staticTexts["Details"].waitForExistence(timeout: 5), "Swiping New promise up shows Details")
        let openIt = app.buttons["Open it"]
        XCTAssertTrue(openIt.waitForExistence(timeout: 5), "New promise should say Basketball is already on today")
        openIt.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Open it should open the promise's sheet")
        sleep(2)
        attachScreenshot(named: "opened-from-new-promise")
        XCTAssertFalse(
            app.staticTexts["Details"].exists, "The promise's sheet should open short, Details below the fold")
    }

    /// Code review, 2026-12-16: once a move saves in place the sheet goes by the new day. Break: a promise moved to
    /// today keeping its day row open and offering Call it off, which is only for before its day.
    @MainActor
    func testAPromiseMovedToTodayGoesByItsNewDay() throws {
        let app = try launchWithJeun()
        let english = Locale(identifier: "en_US")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        let long = { (date: Date) in date.formatted(.dateTime.weekday(.wide).month(.wide).day().locale(english)) }
        // Friends → Jeun → Make a promise, "Lunch" tomorrow.
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let what = app.descendants(matching: .any)["title-words"]
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        app.buttons["promise-day"].tap()
        let tomorrowCell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", long(tomorrow))).firstMatch
        XCTAssertTrue(tomorrowCell.waitForExistence(timeout: 5), "Pick a day should show tomorrow")
        tomorrowCell.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pick '")).firstMatch.tap()
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Pick should go back to New promise")
        what.tap()
        app.descendants(matching: .any)["sheet-title-field"].typeText("Lunch\n")
        app.buttons["Promise it"].tap()
        XCTAssertTrue(waitUntil { !app.buttons["Promise it"].exists }, "Promise it should make it and close")

        // Today → tomorrow on the strip → Lunch → Move it to today.
        let tabs = app.buttons.matching(identifier: "Today").allElementsBoundByIndex.filter(\.isHittable)
        try XCTUnwrap(tabs.max { $0.frame.minY < $1.frame.minY }, "The Today tab should show").tap()
        let short = tomorrow.formatted(.dateTime.weekday(.abbreviated).locale(english))
        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(short), ")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "The strip should show tomorrow")
        tile.tap()
        sleep(2)
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lunch'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "Lunch should be on tomorrow")
        bubble.tap()
        let day = app.buttons["promise-day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5), "Tapping Lunch should open its sheet")
        XCTAssertTrue(app.buttons["Call it off"].exists, "Before its day it's Call it off")
        day.tap()
        let todayCell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", long(.now))).firstMatch
        XCTAssertTrue(todayCell.waitForExistence(timeout: 5), "Pick a day should show today")
        todayCell.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pick '")).firstMatch.tap()
        XCTAssertTrue(app.buttons["saved-undo"].waitForExistence(timeout: 10), "The move should save by itself")
        attachScreenshot(named: "moved-to-today")
        XCTAssertEqual(day.value as? String, "Locked on its day")
        XCTAssertTrue(app.buttons["I can't make it"].exists, "On its day it's I can't make it")
        XCTAssertFalse(app.buttons["Call it off"].exists, "Call it off is only for before its day")
    }

    private func waitUntil(timeout: TimeInterval = 5, _ done: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !done() && Date.now < deadline { usleep(200_000) }
        return done()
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
