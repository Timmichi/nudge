import XCTest

/// Settings › Notifications (specs/012-reminders, spec 10) through the real app against `pnpm dev`, run by hand with the
/// "Nudge Journeys" scheme like the other journeys.
final class NotificationsJourneyTests: XCTestCase {
    /// Break: the Notifications row missing from Settings, the page not reading your choices, or a switch that only
    /// changes on screen, so it's back on the next time you open the page and the 6 PM one still comes.
    @MainActor
    func testASwitchTurnedOffStaysOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        openNotifications(app)

        let dueToday = app.switches["Due today"]
        XCTAssertTrue(dueToday.waitForExistence(timeout: 10), "The page should show Due today")
        XCTAssertEqual(dueToday.value as? String, "1", "Due today starts on (the default)")
        XCTAssertTrue(app.descendants(matching: .any)["Evening review time"].exists, "Evening review has its time")
        attachScreenshot(app, named: "all-on")
        dueToday.switches.firstMatch.tap()
        XCTAssertEqual(dueToday.value as? String, "0")
        sleep(1)

        app.buttons["Back"].firstMatch.tap()
        app.buttons["Notifications"].tap()
        XCTAssertTrue(dueToday.waitForExistence(timeout: 10))
        XCTAssertEqual(dueToday.value as? String, "0", "Due today stays off: the server saved it")
        attachScreenshot(app, named: "one-off")

        // Back on, so the next run starts from the defaults.
        dueToday.switches.firstMatch.tap()
        sleep(1)
    }

    @MainActor private func openNotifications(_ app: XCUIApplication) {
        let menu = app.buttons.matching(NSPredicate(format: "label == 'Menu'"))
        let deadline = Date.now.addingTimeInterval(20)
        while !menu.allElementsBoundByIndex.contains(where: { $0.isHittable }) && Date.now < deadline { sleep(1) }
        menu.allElementsBoundByIndex.first { $0.isHittable }?.tap()
        app.buttons["Settings"].tap()
        let row = app.buttons["Notifications"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Settings should have Notifications")
        row.tap()
    }

    @MainActor private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
