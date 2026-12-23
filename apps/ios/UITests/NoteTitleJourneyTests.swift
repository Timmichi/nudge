import XCTest

/// A note's title through the real app (text-field sweep, 2026-12-22), run by hand with the "Nudge Journeys" scheme
/// against `pnpm dev`, like NotesJourneyTests.
final class NoteTitleJourneyTests: XCTestCase {
    /// Break: tapping an untitled note's title putting the words into the middle of the date ("Tuesday, Dec Sam's
    /// birthday 22"), the title staying one line, or taking more than the 100 characters that are saved.
    @MainActor
    func testATitleReplacesTheDateWrapsAndStopsAt100() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addJeun(app)
        tab(app, "Today")
        let note = app.buttons["New note"]
        XCTAssertTrue(note.waitForExistence(timeout: 20), "＋ Note should show on Today")
        note.tap()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Today's page should open with its title")
        sleep(1)
        let oneLine = title.frame.height

        // The date is the title until you type one: tapping it starts empty.
        title.tap()
        title.typeText("Sam's birthday plans")
        XCTAssertEqual(title.value as? String, "Sam's birthday plans", "The words should replace the date")

        // A long title wraps, and stops at 100 characters.
        title.typeText(" for the whole weekend with everyone from the league and the coaches and their families too")
        sleep(1)
        attachScreenshot(named: "long-title")
        let typed = title.value as? String ?? ""
        XCTAssertEqual(typed.count, 100, "The title should stop at 100 characters")
        XCTAssertTrue(app.staticTexts["0 characters left"].exists, "The counter should say none are left")
        XCTAssertGreaterThan(title.frame.height, oneLine * 2.5, "The title should wrap onto several lines")

        // Return goes on to the first line and the title stays whole.
        title.typeText("\n")
        sleep(1)
        attachScreenshot(named: "after-return")
        XCTAssertEqual(title.value as? String, typed, "Return shouldn't change the title")
        XCTAssertFalse(title.hasFocus, "Return should go on to the first line")
    }

    /// ＋ Note shows on Today once there's a friend.
    @MainActor
    private func addJeun(_ app: XCUIApplication) {
        let add = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = add.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        XCTAssertNotNil(onScreen, "Should show Add a friend")
        onScreen?.tap()
        app.textFields["First name"].typeText("Jeun\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add Jeun"].tap()
        XCTAssertTrue(app.buttons["Jeun"].waitForExistence(timeout: 10), "Jeun should be in the list")
    }

    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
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
