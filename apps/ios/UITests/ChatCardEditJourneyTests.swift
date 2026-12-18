import XCTest

/// Changing a chat card by hand, then promising it (spec 010, "Changing a card by hand"). Run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like the other journeys. The card comes from `-sample-chat`: the local API has
/// no AI key.
final class ChatCardEditJourneyTests: XCTestCase {
    /// With the keyboard down, tap the day, pick another on the tray, ✓; tap the words, add to them, Return; Promise
    /// it. Break: a tray pick not reaching the card, the tray covering the card it changes, Return not keeping the
    /// words, the card changing height at any step (everything under it would jump), or a saved card's rows still
    /// being buttons.
    @MainActor
    func testChangeTheDayAndTheWordsThenPromiseIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()

        let (sample, pick) = Self.days()
        let dayRow = app.buttons[Self.short(sample)]
        XCTAssertTrue(dayRow.waitForExistence(timeout: 5), "The chat should open on the sample card")
        let height = cardHeight(app)

        // With the keyboard down the tray takes its space: the hardest case for keeping the card in sight.
        // (With the simulator's hardware keyboard it never shows.)
        if app.keyboards.firstMatch.exists {
            let chat = app.scrollViews.firstMatch
            chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "A drag should drop the keyboard")
            // The drag also scrolled the chat up: back to the newest, where the card is.
            for _ in 0..<5 where !(dayRow.exists && dayRow.isHittable) { chat.swipeUp() }
        }
        dayRow.tap()
        let trayBar = app.staticTexts["Changing the day"]
        XCTAssertTrue(trayBar.waitForExistence(timeout: 3), "The day tray should open")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertLessThanOrEqual(
            app.buttons["Promise it"].firstMatch.frame.maxY, trayBar.frame.minY,
            "The whole card, Promise it included, should stay in sight above the tray")
        app.buttons[Self.wide(pick)].firstMatch.tap()
        attachScreenshot(named: "1-day-tray")
        app.buttons["Keep it"].firstMatch.tap()
        XCTAssertTrue(app.buttons[Self.short(pick)].waitForExistence(timeout: 3), "The card should show the new day")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Changing the day shouldn't change the card's height")

        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dinner with Noah'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Changing the words"].waitForExistence(timeout: 3), "The box should edit them")
        attachScreenshot(named: "2-words")
        app.typeText(" at Lucia's")
        app.typeText("\n")
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dinner with Noah at Lucia'")).firstMatch
                .waitForExistence(timeout: 3), "Return should keep the words")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Changing the words shouldn't change the card's height")

        app.buttons["Promise it"].firstMatch.tap()
        let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Promised · Dinner with Noah at'"))
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 10), "The button's row should become the saved line")
        attachScreenshot(named: "3-saved")
        XCTAssertFalse(app.buttons[Self.short(pick)].exists, "A saved card's day shouldn't be a button")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Saving shouldn't change the card's height")
    }

    /// From the words' top to the Details row's bottom: the card's rows, which keep one height.
    @MainActor
    private func cardHeight(_ app: XCUIApplication) -> CGFloat {
        detailsRow(app).frame.maxY - app.staticTexts["What"].firstMatch.frame.minY
    }

    /// The card's last row.
    @MainActor
    private func detailsRow(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Add details' OR label == 'No details'")).firstMatch
    }

    /// The sample card's day (two days from today) and a day in the same week to move it to.
    private static func days() -> (sample: Date, pick: Date) {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        // The app's day starts at 3 AM.
        let today = calendar.startOfDay(for: Date().addingTimeInterval(-3 * 3600))
        let sample = calendar.date(byAdding: .day, value: 2, to: today)!
        let monday = calendar.component(.weekday, from: sample) == 2
        return (sample, calendar.date(byAdding: .day, value: monday ? 1 : -1, to: sample)!)
    }

    /// "Fri, Dec 18", as the card's day row says it.
    private static func short(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Friday, December 18", as the day picker reads a day.
    private static func wide(_ day: Date) -> String { day.formatted(.dateTime.weekday(.wide).month(.wide).day()) }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
