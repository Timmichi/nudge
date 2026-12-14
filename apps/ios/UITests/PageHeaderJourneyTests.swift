import XCTest

/// The list tabs' headers line up (spec 009): switching between Coming up and Friends, the menu and the big title stay
/// where they are. Run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like the other journeys.
final class PageHeaderJourneyTests: XCTestCase {
    // Break: a tab building its own header (a different top padding, or no small line) moves its menu or title.
    @MainActor
    func testTheMenuAndTitleSitInTheSamePlaceOnEveryListTab() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        testSignIn.tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")

        tab(app, "Coming up")
        let comingUp = header(app, title: "Coming up")
        attachScreenshot(app, named: "1-coming-up")
        tab(app, "Friends")
        let friends = header(app, title: "Friends")
        attachScreenshot(app, named: "2-friends")

        XCTAssertEqual(friends.title.minY, comingUp.title.minY, accuracy: 0.5, "The titles should sit in one place")
        XCTAssertEqual(friends.menu, comingUp.menu, "The menu should sit in one place")
    }

    // Break: the box staying open when Send says it's not built yet, so its frost covers the words (from CodeRabbit), or
    // closing it throwing away what was typed.
    @MainActor
    func testSendSaysComingSoonAboveTheBoxAndKeepsTheWords() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")
        tab(app, "Friends")
        app.buttons["Tell Nudge anything"].firstMatch.tap()
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The box should open")
        field.typeText("Call Sam")
        app.buttons["Send"].tap()
        let soon = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "coming soon")).firstMatch
        XCTAssertTrue(soon.waitForExistence(timeout: 5), "Send should say it's coming soon")
        XCTAssertTrue(soon.isHittable, "The words should be above everything, not under the box's frost")
        XCTAssertFalse(app.buttons["Send"].exists, "The box should close")
        attachScreenshot(app, named: "soon-above")
        app.buttons["Tell Nudge anything"].firstMatch.tap()
        let again = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        XCTAssertEqual(again.value as? String, "Call Sam", "What was typed should still be there")
    }

    // Break: the empty Today never showing what its bottom says (it showed only on a board with bubbles).
    @MainActor
    func testTheMicOnTheEmptyTodaySaysComingSoon() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")
        app.buttons["Talk to Nudge"].firstMatch.tap()
        let soon = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "coming soon"))
        XCTAssertTrue(soon.firstMatch.waitForExistence(timeout: 5), "The mic should say it's coming soon")
        XCTAssertEqual(soon.count, 1, "Once, not twice")
    }

    // Break: the edge swipe never reaching the drawer (a gesture lost under the list's own scroll) leaves it shut.
    @MainActor
    func testASwipeFromTheLeftEdgeOpensTheDrawer() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")
        tab(app, "Friends")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 6, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 240, dy: 0)))
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5), "The drawer should open, with Settings")
    }

    // spec 009: every tab's page stays loaded while another shows, so it keeps its state. Break: a page built afresh
    // on each tab change (one `if` per tab, as before) forgets the filter picked on it.
    @MainActor
    func testATabKeepsWhatYouPickedThroughAnotherTab() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")
        tab(app, "Coming up")
        app.buttons["Reminders"].firstMatch.tap()
        let soon = app.staticTexts["Reminders are coming soon."]
        XCTAssertTrue(soon.waitForExistence(timeout: 5), "The Reminders filter should show")

        tab(app, "Friends")
        tab(app, "Coming up")
        XCTAssertTrue(soon.waitForExistence(timeout: 2), "Coming up should still be on Reminders")
    }

    /// The page's big title (the topmost element with that label; the tab bar has one too, at the bottom) and the menu.
    @MainActor
    private func header(_ app: XCUIApplication, title: String) -> (title: CGRect, menu: CGRect) {
        let titles = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title))
        XCTAssertTrue(titles.firstMatch.waitForExistence(timeout: 10), "\(title) should show its title")
        let menus = app.buttons.matching(NSPredicate(format: "label == 'Menu'"))
        XCTAssertTrue(menus.firstMatch.waitForExistence(timeout: 10), "\(title) should show the menu")
        let top = titles.allElementsBoundByIndex.map(\.frame).filter { !$0.isEmpty }.min { $0.minY < $1.minY }
        let menu = menus.allElementsBoundByIndex.filter(\.isHittable).map(\.frame).first
        return (top ?? .null, menu ?? .null)
    }

    /// Taps a tab (the lowest button with its name), then waits for its page's small line under the menu to change.
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).element(boundBy: 1)
                .waitForExistence(timeout: 10), "\(name) should open")
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
