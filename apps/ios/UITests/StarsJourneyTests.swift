import XCTest

/// Stars on Today, the pill they share with the flame, and the flame and stars page (specs/008-stars-streak, "Stars" and
/// "The streak"), run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like the other journeys.
final class StarsJourneyTests: XCTestCase {
    /// "The biggest thing per friend per day earns", and "a bubble shows live what it would still add, never ★ 0". With
    /// one friend the samples are all Noah's: Basketball (meet up, 40), "Ask how the offer went" (a text, 10) and his
    /// birthday (a text, 10). Did it on the birthday: Basketball drops to 30 and the other text to no number.
    /// Then the pill at the top says 110 (100 for your first friend), and the page it opens lists each kind's value behind its star tile.
    /// Break: Today not read again after a done (the old numbers stay), a bubble that would add nothing showing "★ 0",
    /// the stars never reaching the pill, or the tile opening nothing.
    @MainActor
    func testAFriendsBubblesTakeTheirNewNumberAndThePageListsTheValues() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        fillTodayWithSamples(app)

        let basketball = bubble(app, "Basketball")
        XCTAssertTrue(basketball.waitForExistence(timeout: 10), "Today should show the sample bubbles")
        XCTAssertTrue(basketball.label.hasSuffix(", 40 stars"), basketball.label)
        XCTAssertTrue(bubble(app, "Ask how the offer went").label.hasSuffix(", 10 stars"))
        // The bubbles drift in and settle.
        sleep(2)
        let birthday = bubble(app, "Wish a happy birthday")
        birthday.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let didIt = app.buttons["Did it"]
        XCTAssertTrue(didIt.waitForExistence(timeout: 5), "Tapping the birthday should open its sheet")
        didIt.tap()

        let dropped = expectation(
            for: NSPredicate(format: "label ENDSWITH ', 30 stars'"), evaluatedWith: bubble(app, "Basketball"))
        wait(for: [dropped], timeout: 10)
        let offer = bubble(app, "Ask how the offer went").label
        XCTAssertFalse(offer.contains("stars"), "A bubble that would add nothing shows no number: \(offer)")
        let pill = app.buttons.matching(NSPredicate(format: "label ENDSWITH '110 stars'")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "The pill should count the 10 stars on top of the 100")
        attachScreenshot(named: "1-after-the-birthday")

        pill.tap()
        let tile = app.buttons.matching(NSPredicate(format: "label == '110 stars' AND identifier != 'streak-pill'"))
            .firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "The page's star tile should show the pill's count")
        tile.tap()
        let week = app.descendants(matching: .any)["This week, 10 of 400 stars"]
        XCTAssertTrue(week.waitForExistence(timeout: 10), "The star's tile should show the week's stars")
        for row in [
            "Text, 10 stars", "Think of them, 10 stars", "Call, 20 stars", "Play, 20 stars", "Give, 40 stars",
            "Help, 40 stars", "Meet up, 40 stars",
        ] {
            XCTAssertTrue(app.descendants(matching: .any)[row].exists, "The page should list \(row)")
        }
        attachScreenshot(named: "2-stars-picked")
    }

    /// The flame "starts with your first catch-up": before it, the pill at the top of Today holds only the stars (100 for
    /// your first friend), and it still opens the page; the drawer shows no flame either. The pill with a flame is in
    /// CheckInJourneyTests. Break: a "0" and its faded flame showing, or the pill opening nothing.
    @MainActor
    func testWithNoFlameThePillOpensThePage() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        tab(app, "Today")

        // Found by what VoiceOver reads: one button, with no "0 day streak" in it.
        let pill = app.buttons["100 stars"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "The pill should show the stars alone")
        attachScreenshot(named: "3-no-flame")
        pill.tap()
        let milestone = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Next milestone, '")
        ).firstMatch
        XCTAssertTrue(milestone.waitForExistence(timeout: 10), "The pill should open the page")
        attachScreenshot(named: "3-no-flame-page")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(milestone.waitForNonExistence(timeout: 5), "A swipe down should close the page")

        app.buttons["Menu"].firstMatch.tap()
        // Today's own pill, still there behind the drawer, is a button; the drawer's stars aren't.
        XCTAssertTrue(
            app.otherElements["100 stars"].waitForExistence(timeout: 5), "The drawer should show the stars")
        XCTAssertFalse(app.descendants(matching: .any)["0 day streak"].exists, "The drawer should show no flame")
        attachScreenshot(named: "4-no-flame-drawer")
    }

    /// Tim, 2026-12-16: after a done, the pill with Undo "keeps showing up on these other pages", sliding in again on
    /// every tab. The pill belongs under Today's strip (main spec F7), so Coming up shows none, checked about a second
    /// after the pill shows, well inside Undo's 6 s. (Later checks can't be timed: XCUITest waits for the Undo ring to
    /// stop turning before it counts, and by then the 6 s are over. TodayStoreTests covers where each pill belongs.)
    /// Break: the tabs' shared pill drawing Today's pill wherever Today's board isn't showing it.
    @MainActor
    func testTheDonePillStaysOnToday() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        fillTodayWithSamples(app)

        let birthday = bubble(app, "Wish a happy birthday")
        XCTAssertTrue(birthday.waitForExistence(timeout: 10), "Today should show the sample bubbles")
        // The bubbles drift in and settle.
        sleep(2)
        birthday.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let didIt = app.buttons["Did it"]
        XCTAssertTrue(didIt.waitForExistence(timeout: 5), "Tapping the birthday should open its sheet")
        didIt.tap()
        let undos = app.buttons.matching(NSPredicate(format: "label == 'Undo'"))
        XCTAssertTrue(undos.firstMatch.waitForExistence(timeout: 5), "The done pill should show with Undo")

        tab(app, "Coming up")
        // Today's page stays loaded under the others, unseen and untappable, so only a tappable Undo counts.
        XCTAssertEqual(
            undos.allElementsBoundByIndex.filter(\.isHittable).count, 0, "Coming up should show no done pill")
        attachScreenshot(named: "4-coming-up-after-a-done")
    }

    /// Taps a tab (the lowest button with its name, in the tab bar).
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
    }

    /// One bubble on Today, by words it shows.
    @MainActor
    private func bubble(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Adds a friend from the empty Today's Add a friend (the one on screen; the hidden Friends tab has its own).
    @MainActor
    private func addFriend(_ name: String, _ app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = buttons.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        XCTAssertNotNil(onScreen, "Should land on Today, with Add a friend")
        onScreen?.tap()
        app.textFields["First name"].typeText(name + "\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add \(name)"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
    }

    /// Settings' "Fill Today with samples" (Debug and Staging builds), then back to Today.
    @MainActor
    private func fillTodayWithSamples(_ app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label == 'Menu'")).allElementsBoundByIndex.first { $0.isHittable }?
            .tap()
        app.buttons["Settings"].tap()
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fill Today with samples'")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "Settings should have the staging rows")
        fill.tap()
        let done = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Go back to Today'"))
            .firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "The samples should be added")
        app.buttons["Back"].tap()
        let today = app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        today?.tap()
    }
}
