import XCTest

/// The check-in sheet through the real app (F7 task 8), run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like FriendsJourneyTests. The server's GET and POST /check-in come with F7 task 5, so until then the
/// days come from the app's pretend check-in (`-checkInSample`) for your first three friends.
final class CheckInJourneyTests: XCTestCase {
    // Break: the sheet not opening by itself on the first open, Submit going before every row has an answer, a No on
    // a promise not asking "Still want to…?", Later leaving no way back (the pill under the strip), or days away
    // shown as if it were only yesterday.
    @MainActor
    func testTheCheckInAsksAboutYesterday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriends(app, ["Priya", "Noah", "Leo"])
        app.terminate()

        app.launchArguments = ["-appearance", "light", "-checkInSample", "yesterday"]
        app.launch()
        XCTAssertTrue(
            app.staticTexts["Did these happen yesterday?"].waitForExistence(timeout: 20),
            "The check-in should open by itself on the first open")
        let submit = app.buttons["Submit · 3 left"]
        XCTAssertTrue(submit.exists, "Submit should say how many are left")
        XCTAssertFalse(submit.isEnabled, "Submit should stay faded until every row has an answer")
        attachScreenshot(named: "1-yesterday")

        app.buttons.matching(NSPredicate(format: "label == 'Yes'")).element(boundBy: 0).tap()
        app.buttons["Move to today"].tap()
        app.buttons.matching(NSPredicate(format: "label == 'Yes'")).element(boundBy: 2).tap()
        XCTAssertTrue(app.buttons["Submit"].isEnabled, "Every row answered should turn Submit on")
        attachScreenshot(named: "2-ready")

        app.buttons["No"].tap()
        XCTAssertTrue(
            app.staticTexts["Still want to call Priya?"].waitForExistence(timeout: 5),
            "A No on a promise should ask what happens to it")
        let skips = app.buttons.matching(NSPredicate(format: "label == 'Skip'")).allElementsBoundByIndex
        XCTAssertTrue(skips.contains { $0.isSelected }, "Skip should be picked unless changed")
        attachScreenshot(named: "3-after-a-no")

        app.buttons["Later"].tap()
        let pill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '3 to settle'")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "Later should leave the pill under the strip")
        attachScreenshot(named: "4-later")
        pill.tap()
        XCTAssertTrue(
            app.staticTexts["Did these happen yesterday?"].waitForExistence(timeout: 5), "The pill should open it again"
        )

        app.terminate()
        app.launchArguments = ["-appearance", "light", "-checkInSample", "several"]
        app.launch()
        XCTAssertTrue(
            app.staticTexts["Welcome back. Did these happen?"].waitForExistence(timeout: 20),
            "After days away the check-in should say Welcome back")
        attachScreenshot(named: "5-several-days")
    }

    /// Adds friends from the empty Today, then Friends' + (Close friends each).
    @MainActor
    private func addFriends(_ app: XCUIApplication, _ names: [String]) {
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        for (index, name) in names.enumerated() {
            let deadline = Date.now.addingTimeInterval(20)
            var onScreen: XCUIElement?
            while onScreen == nil && Date.now < deadline {
                onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
                if onScreen == nil { sleep(1) }
            }
            XCTAssertNotNil(onScreen, "Add a friend should be on screen (friend \(index + 1))")
            onScreen?.tap()
            XCTAssertTrue(app.textFields["First name"].waitForExistence(timeout: 5))
            app.textFields["First name"].typeText(name)
            app.buttons["Next"].tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
            app.buttons["Add \(name)"].tap()
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
        }
    }

    private func attachScreenshot(named name: String) {
        // Lets a tapped button's highlight fade, so the screenshot shows the chosen answer as it stays.
        Thread.sleep(forTimeInterval: 0.8)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
