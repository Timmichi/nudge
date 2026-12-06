import XCTest

/// Adding friends through the real app (spec F2, flow 1), run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like SignInJourneyTests.
final class FriendsJourneyTests: XCTestCase {
    // Break: the add sheet not sending, or the list not reading the server again afterwards, leaves the new friend
    // missing from the list; "How close" not filling in a rhythm leaves them without a status line.
    @MainActor
    func testAddingAFriendPutsThemInTheList() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        testSignIn.tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")

        // The empty Today's button opens Friends with the add sheet.
        app.buttons["Add a friend"].firstMatch.tap()
        let name = app.textFields["Their name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Add a friend should open the add sheet")
        name.typeText("Noah Lee")
        attachScreenshot(named: "1-name")
        app.buttons["Next"].tap()

        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        XCTAssertTrue(app.staticTexts["Catch up: every 2 weeks"].exists, "Close friends should fill in every 2 weeks")
        attachScreenshot(named: "2-how-close")
        app.buttons["Add Noah Lee"].tap()

        // A new friend's rhythm counts from today, so every 2 weeks is due in 14 days: Everyone else.
        let row = app.buttons["Noah Lee"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The new friend should be in the list")
        XCTAssertTrue((row.value as? String)?.hasPrefix("Rhythm due") == true, "The row should show their rhythm")

        // Search ends with "Add … as a friend", which starts the sheet with what was typed.
        app.textFields["Search friends"].tap()
        app.textFields["Search friends"].typeText("Priya")
        let addTyped = app.buttons["Add “Priya” as a friend"]
        XCTAssertTrue(addTyped.waitForExistence(timeout: 5), "Search should end with Add … as a friend")
        attachScreenshot(named: "3-search")
        addTyped.tap()
        XCTAssertEqual(app.textFields["Their name"].value as? String, "Priya", "The sheet should start with Priya")
        app.buttons["Next"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inner circle'")).firstMatch.tap()
        app.buttons["Add Priya"].tap()
        app.buttons["Clear search"].tap()
        XCTAssertTrue(app.buttons["Priya"].waitForExistence(timeout: 10), "Priya should be in the list")
        // The keyboard's search key puts the keyboard away.
        app.keyboards.buttons["search"].tap()
        attachScreenshot(named: "4-list")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        // Lets a tapped button's highlight fade, so the screenshot shows the chosen answer as it stays.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
