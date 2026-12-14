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
        addAFriendOnToday(app)
        let name = app.textFields["First name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Add a friend should open the add sheet")
        name.typeText("Noah")
        app.textFields["Optional"].tap()
        app.textFields["Optional"].typeText("Lee")
        attachScreenshot(named: "1-name")
        app.buttons["Next"].tap()

        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        XCTAssertTrue(app.staticTexts["Catch up: every 2 weeks"].exists, "Close friends should fill in every 2 weeks")
        attachScreenshot(named: "2-how-close")
        app.buttons["Add Noah"].tap()

        // A new friend's rhythm counts from today, so every 2 weeks is due in 14 days: Everyone else. The list shows
        // the first name only (specs/003-friends, "Names and contact photo").
        let row = app.buttons["Noah"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The new friend should be in the list")
        XCTAssertTrue((row.value as? String)?.hasPrefix("Rhythm due") == true, "The row should show their rhythm")

        // Today stays loaded under Friends (spec 009) and reads again after the change: no longer the empty Today.
        // Break: Today kept as it was when you left it, still asking for a first friend.
        tab(app, "Today")
        let emptyToday = app.staticTexts["Add a friend and Nudge will put a few things to do for them here each day."]
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: emptyToday)
        wait(for: [gone], timeout: 10)
        tab(app, "Friends")

        // Search, at the bottom (spec 009), ends with "Add … as a friend", which starts the sheet with what was typed.
        app.buttons["Search"].tap()
        XCTAssertTrue(app.textFields["Search friends"].waitForExistence(timeout: 5), "Search should open its field")
        app.textFields["Search friends"].typeText("Priya")
        let addTyped = app.buttons["Add “Priya” as a friend"]
        XCTAssertTrue(addTyped.waitForExistence(timeout: 5), "Search should end with Add … as a friend")
        attachScreenshot(named: "3-search")
        addTyped.tap()
        XCTAssertEqual(app.textFields["First name"].value as? String, "Priya", "The sheet should start with Priya")
        app.buttons["Next"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inner circle'")).firstMatch.tap()
        app.buttons["Add Priya"].tap()
        app.buttons["Clear search"].tap()
        XCTAssertTrue(app.buttons["Priya"].waitForExistence(timeout: 10), "Priya should be in the list")
        // The keyboard's search key puts the keyboard away.
        app.keyboards.buttons["search"].tap()
        attachScreenshot(named: "4-list")
    }

    // spec F2, flow 3: hold a row → Take a break folds them at the bottom; End break brings them back; Remove asks
    // first and deletes them. Break: a menu action not reaching the server, or the list not being read again.
    @MainActor
    func testBreakAndRemoveFromTheRowMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Sam")
        app.buttons["Next"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Good friends'")).firstMatch.tap()
        app.buttons["Add Sam"].tap()

        let sam = app.buttons["Sam"]
        XCTAssertTrue(sam.waitForExistence(timeout: 10), "Sam should be in the list")
        sam.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Take a break"].waitForExistence(timeout: 5), "Holding a row should open its menu")
        attachScreenshot(named: "5-row-menu")
        app.buttons["Take a break"].tap()
        let month = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'A month'")).firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5), "Take a break should ask for how long")
        month.tap()
        attachScreenshot(named: "6-break-sheet")
        app.buttons["Take a break"].firstMatch.tap()

        let fold = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Taking a break'")).firstMatch
        XCTAssertTrue(fold.waitForExistence(timeout: 10), "Sam should be folded under Taking a break")
        XCTAssertFalse(app.buttons["Sam"].exists, "The fold should start closed")
        fold.tap()
        XCTAssertTrue(app.buttons["Sam"].waitForExistence(timeout: 5), "Opening the fold should show Sam")
        attachScreenshot(named: "7-break-fold")

        app.buttons["Sam"].press(forDuration: 1)
        app.buttons["End break"].tap()
        XCTAssertTrue(fold.waitForNonExistence(timeout: 10), "Ending the break should empty the fold")

        app.buttons["Sam"].press(forDuration: 1)
        app.buttons["Remove Sam"].tap()
        XCTAssertTrue(app.buttons["Cancel, keep Sam"].waitForExistence(timeout: 5), "Remove should ask first")
        attachScreenshot(named: "8-remove")
        app.buttons["Remove Sam"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Sam"].waitForNonExistence(timeout: 10), "Sam should be gone")
        XCTAssertTrue(app.staticTexts["Who do you want to keep up with?"].exists, "No friends left: the empty list")
    }

    // spec 006 "Screens" 2: tapping a friend opens their page; "Nudges a day" saves at once and is still there when the
    // page opens again. Break: the row tap not opening the page, or the choice not reaching the server.
    @MainActor
    func testNudgesADayOnTheFriendsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Ana")
        app.buttons["Next"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add Ana"].tap()

        let ana = app.buttons["Ana"]
        XCTAssertTrue(ana.waitForExistence(timeout: 10), "Ana should be in the list")
        ana.tap()
        let two = app.buttons["2"]
        XCTAssertTrue(two.waitForExistence(timeout: 5), "Tapping a friend should open their page")
        two.tap()
        attachScreenshot(named: "8-friend-page")
        app.buttons["Friends"].firstMatch.tap()
        XCTAssertTrue(ana.waitForExistence(timeout: 5), "Back should go to the list")
        ana.tap()
        XCTAssertTrue(two.waitForExistence(timeout: 5), "The page should open again")
        let chosen = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: two)
        XCTAssertEqual(XCTWaiter().wait(for: [chosen], timeout: 10), .completed, "Nudges a day should still be 2")
    }

    /// Taps the empty Today's "Add a friend" once Today shows. Every tab's page stays loaded (spec 009) and UI tests see
    /// the hidden ones too, so Friends has its own "Add a friend" in the list: this is the one on screen.
    @MainActor
    private func addAFriendOnToday(_ app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = buttons.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        XCTAssertNotNil(onScreen, "Should land on Today, with Add a friend")
        onScreen?.tap()
    }

    /// Taps a tab: the lowest button with its name (Today's day card is called Today too).
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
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
