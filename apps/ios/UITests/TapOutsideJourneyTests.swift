import XCTest

/// A tap outside what's open puts it away (spec 009, "A tap outside"): the reminders tray, and search. Run by hand with
/// the "Nudge Journeys" scheme against `pnpm dev`, like the other journeys.
final class TapOutsideJourneyTests: XCTestCase {
    /// Tim, 2026-12-14: tapping outside the reminders tray left it open. Break: nothing over the page catching the tap
    /// (the tray stays open), or a catch that lets the tap through (the bubble's card opens as the tray closes).
    @MainActor
    func testATapOutsideTheTrayClosesItAndNothingElse() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        fillTodayWithSamples(app)

        let run = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Go for a run"))
            .firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 10), "Today should show the sample bubbles")
        // The bubbles drift in and settle.
        sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminders'")).firstMatch.tap()
        let tray = app.buttons["Close reminders"]
        XCTAssertTrue(tray.waitForExistence(timeout: 5), "The reminders button should open the tray")
        attachScreenshot(named: "1-tray-open")

        run.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(tray.waitForNonExistence(timeout: 5), "A tap outside the tray should close it")
        // The promise's card: its title.
        let card = app.descendants(matching: .any)["title-words"]
        XCTAssertFalse(card.waitForExistence(timeout: 2), "The tap that closes the tray shouldn't open the bubble")

        // With nothing open, the same tap opens the bubble's card: the tap above did reach the bubble's spot.
        run.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Tapping the bubble should open its card")
    }

    /// Tim, 2026-12-14: tapping outside search left the keyboard and the field up. Break: nothing catching a tap with
    /// search open (the field stays), a catch that lets the tap through with nothing typed (the friend's page opens),
    /// or one that swallows a tap on a result (the friend's page never opens).
    @MainActor
    func testATapOutsideSearchPutsItAway() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)

        let noah = app.buttons["Noah"]
        let field = app.textFields["Search friends"]
        let search = app.buttons["Search"]
        let friendPage = app.buttons["2"]
        XCTAssertTrue(noah.waitForExistence(timeout: 10), "Noah should be in the list")

        // Nothing typed: a tap on a row only puts search away, back into its button.
        search.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Search should open its field")
        noah.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "A tap outside empty search should close it")
        XCTAssertTrue(search.waitForExistence(timeout: 5), "Search should fold back into its button")
        XCTAssertFalse(friendPage.waitForExistence(timeout: 2), "The tap that closes search shouldn't open Noah")

        // Something typed: a tap outside puts the keyboard away and keeps the field and what it found.
        search.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("No")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists, "Typing should have the keyboard up")
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Friends'")).firstMatch
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5), "A tap outside search should put the keyboard away")
        XCTAssertEqual(field.value as? String, "No", "What was typed should stay")
        XCTAssertTrue(noah.isHittable, "Noah should still be found")
        attachScreenshot(named: "2-search-folded-with-words")

        // A result still opens with the keyboard up.
        field.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping the field should bring the keyboard back")
        noah.tap()
        XCTAssertTrue(friendPage.waitForExistence(timeout: 5), "Tapping a result should open it")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        // Lets the morph settle, so the screenshot shows where things stay.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Adds a friend from the empty Today's Add a friend (the one on screen; the hidden Friends tab has its own).
    /// Leaves Friends showing.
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
        // The keyboard covers the sheet's Next; its own "next" key does the same.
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
