import XCTest

/// Time of day on a promise (specs/012-reminders, point 7), through the real app against `pnpm dev`, run by hand with the
/// "Nudge Journeys" scheme like the other journeys.
final class TimeOfDayJourneyTests: XCTestCase {
    /// Dinner with Noah tomorrow evening: the choice brings "Reminds you at 5 PM" and moves nothing on the card. Made, it
    /// opens on Evening. Its reminder moved by hand stays when another part is picked, and switched off, the line says No
    /// reminder. Break: a tap moving the rows under it, the evening lost on the way to the server and back, or your own
    /// reminder replaced by a default.
    @MainActor
    func testAPromiseForTheEvening() throws {
        let app = try launchWithNoah()
        newPromise(app, words: "Dinner")
        let countsAs = app.buttons["Counts as Meet up"]
        let evening = app.buttons["Evening"]
        XCTAssertTrue(evening.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No reminder"].exists, "Nothing picked: no reminder")
        attachScreenshot(named: "1-nothing-picked")
        let before = [countsAs.frame.minY, evening.frame.minY, app.buttons["Promise it"].frame.minY]
        evening.tap()
        XCTAssertTrue(app.buttons["Reminds you at 5 PM"].waitForExistence(timeout: 5))
        XCTAssertTrue(evening.isSelected)
        attachScreenshot(named: "2-evening")
        XCTAssertEqual(
            [countsAs.frame.minY, evening.frame.minY, app.buttons["Promise it"].frame.minY], before,
            "Nothing should move when a choice is tapped")
        evening.tap()
        XCTAssertTrue(app.staticTexts["No reminder"].waitForExistence(timeout: 3), "Tapped again it comes off")
        XCTAssertEqual(countsAs.frame.minY, before[0], "Nothing should move when it comes off")
        evening.tap()
        app.buttons["Promise it"].tap()
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should make it and close")

        open(app, "Dinner")
        XCTAssertTrue(evening.waitForExistence(timeout: 5))
        XCTAssertTrue(evening.isSelected, "The made promise should be for the evening")
        app.buttons["Reminds you at 5 PM"].tap()
        let ping = app.buttons.matching(NSPredicate(format: "label CONTAINS '5 PM'")).firstMatch
        XCTAssertTrue(ping.waitForExistence(timeout: 5), "Change should show its time")
        attachScreenshot(named: "3-reminder")
        ping.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "A tap on its time should open the wheel")
        wheel.adjust(toPickerWheelValue: "4")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remind me Tomorrow'")).firstMatch.tap()
        app.buttons["Done"].firstMatch.tap()
        let own = app.buttons["Reminds you at 4 PM"]
        XCTAssertTrue(own.waitForExistence(timeout: 10), "The card should say the time you moved it to")

        app.buttons["Morning"].tap()
        XCTAssertTrue(app.buttons["saved-undo"].waitForExistence(timeout: 10), "Morning should save by itself")
        XCTAssertTrue(app.buttons["Morning"].isSelected)
        XCTAssertTrue(own.exists, "A reminder you moved yourself should stay")
        attachScreenshot(named: "4-own-reminder-stays")

        own.tap()
        let on = app.switches.firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 5), "Change should have its switch")
        on.switches.firstMatch.exists ? on.switches.firstMatch.tap() : on.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["No reminder"].waitForExistence(timeout: 10), "Off, the line should say so")
        XCTAssertTrue(app.buttons["Morning"].isSelected, "The part of the day stays")
        attachScreenshot(named: "5-off")
    }

    /// The same card with the most words it can hold, over a week away, where the reminder line is two lines long from the
    /// start. Break: the card growing when Evening brings the longer line, a word cut short, or "no" typed for the time
    /// leaving the evening on.
    @MainActor
    func testALongLineMovesNothing() throws {
        let app = try launchWithNoah()
        // Ten days ahead, as its number: the next one with that number.
        let farDay = Calendar.current.component(.day, from: Calendar.current.date(byAdding: .day, value: 10, to: .now)!)
        newPromise(app, words: "Dinner at Lucia's on the corner of Fifth", day: String(farDay))
        let countsAs = app.buttons["Counts as Meet up"]
        XCTAssertTrue(app.staticTexts["No reminder"].waitForExistence(timeout: 5))
        attachScreenshot(named: "6-long-nothing-picked")
        let before = countsAs.frame.minY
        app.buttons["Evening"].tap()
        let line = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Reminds you' AND label ENDSWITH 'and at 5 PM on the day'"))
        XCTAssertTrue(line.firstMatch.waitForExistence(timeout: 5), "It should say both reminders")
        attachScreenshot(named: "7-long-evening")
        XCTAssertEqual(countsAs.frame.minY, before, "The longer line should have had its room")

        // Through the keyboard again: Return keeps the words and the day, then "no" for the time.
        app.buttons["title-pencil"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("\n")
        XCTAssertTrue(app.textFields["Day"].waitForExistence(timeout: 3))
        app.typeText("\n")
        XCTAssertTrue(app.textFields["Time"].waitForExistence(timeout: 3))
        app.typeText("no\n")
        XCTAssertTrue(app.staticTexts["No reminder"].waitForExistence(timeout: 5), "No time, so no reminder")
        XCTAssertFalse(app.buttons["Evening"].isSelected)
    }

    // MARK: Helpers

    /// Signed in, with Noah as the only friend. `TEST_RUNNER_APPEARANCE=dark` takes the pictures in dark.
    @MainActor
    private func launchWithNoah() throws -> XCUIApplication {
        let app = XCUIApplication()
        let look = ProcessInfo.processInfo.environment["APPEARANCE"] ?? "light"
        app.launchArguments = ["--reset-session", "-appearance", look]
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
        app.textFields["First name"].typeText("Noah\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Noah"].tap()
        XCTAssertTrue(app.buttons["Noah"].waitForExistence(timeout: 10), "Noah should be in the list")
        return app
    }

    /// The tab at the bottom of the screen: a sheet or a day can have a button with the same name.
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
    }

    /// Opens tomorrow's promise from Coming up.
    @MainActor
    private func open(_ app: XCUIApplication, _ words: String) {
        tab(app, "Coming up")
        let made = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: 10), "The promise should be on Coming up")
        XCTAssertTrue(made.label.localizedCaseInsensitiveContains("evening"), "It should say evening: \(made.label)")
        attachScreenshot(named: "coming-up")
        made.tap()
    }

    @MainActor
    private func newPromise(_ app: XCUIApplication, words: String, day: String = "tom") {
        tab(app, "Today")
        app.buttons["New promise"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "It should open with the keyboard up")
        XCTAssertTrue(app.buttons["Noah"].waitForExistence(timeout: 5))
        app.typeText("noa")
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        app.typeText("\(words)\n")
        XCTAssertTrue(app.textFields["Day"].waitForExistence(timeout: 3), "Return should go to Day")
        app.typeText("\(day)\n")
        XCTAssertTrue(app.textFields["Time"].waitForExistence(timeout: 3), "Return should go to the time")
        app.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
