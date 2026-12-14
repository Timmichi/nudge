import XCTest

/// The tabs' headers line up (Tim, 2026-12-14): switching between Today, Coming up and Friends, the big title and the
/// gear stay where they are. Run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like the other journeys.
final class PageHeaderJourneyTests: XCTestCase {
    // Break: a tab's header losing (or never getting) the small line above its title, or a different top padding,
    // moves its title and gear up or down from Today's.
    @MainActor
    func testTheTitleAndGearSitInTheSamePlaceOnEveryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        testSignIn.tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")

        let today = header(app, title: "Today")
        attachScreenshot(app, named: "1-today")
        tab(app, "Coming up", shows: "Search coming up")
        let comingUp = header(app, title: "Coming up")
        attachScreenshot(app, named: "2-coming-up")
        tab(app, "Friends", shows: "Search friends")
        let friends = header(app, title: "Friends")
        attachScreenshot(app, named: "3-friends")

        for (name, other) in [("Coming up", comingUp), ("Friends", friends)] {
            XCTAssertEqual(
                other.title.minY, today.title.minY, accuracy: 0.5, "\(name)'s title should sit where Today's does")
            XCTAssertEqual(
                other.gear.minY, today.gear.minY, accuracy: 0.5, "\(name)'s gear should sit where Today's does")
            XCTAssertEqual(
                other.gear.maxX, today.gear.maxX, accuracy: 0.5, "\(name)'s gear should line up with Today's")
        }
    }

    /// The page's big title (the topmost element with that label; the tab bar has one too, at the bottom) and its gear.
    @MainActor
    private func header(_ app: XCUIApplication, title: String) -> (title: CGRect, gear: CGRect) {
        let titles = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
        XCTAssertTrue(titles.firstMatch.waitForExistence(timeout: 10), "\(title) should show its title")
        let gears = app.buttons.matching(NSPredicate(format: "label == 'Settings'"))
        XCTAssertTrue(gears.firstMatch.waitForExistence(timeout: 10), "\(title) should show the gear")
        let top = titles.allElementsBoundByIndex.map(\.frame).filter { !$0.isEmpty }.min { $0.minY < $1.minY }
        let gear = gears.allElementsBoundByIndex.filter(\.isHittable).map(\.frame).first
        return (top ?? .null, gear ?? .null)
    }

    /// Taps a tab, then waits for its page's own search field, so the frames read next are that page's, not the last.
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String, shows search: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
        XCTAssertTrue(app.textFields[search].waitForExistence(timeout: 10), "\(name) should open")
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
