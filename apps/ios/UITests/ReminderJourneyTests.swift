import XCTest

/// Reminders by hand (specs/012-reminders, spec 1 and 4), through the real app against `pnpm dev`: run by hand with the
/// "Nudge Journeys" scheme, like the other journeys. The simulator needs its on-screen keyboard (I/O › Keyboard ›
/// Connect Hardware Keyboard off).
final class ReminderJourneyTests: XCTestCase {
    /// Spec 1 and 4: ＋ Reminder opens the card for Just me with the server's default ping; Save reminder makes it, and
    /// it's in the tray with the button's count at 1. Its ping is still to come (an hour from now), so ticking it asks
    /// "Keep your reminder for …?"; Mark it done takes it out, with the Undo pill, and the count goes to 0.
    /// Break: the card not saving, the tray not reading Today's reminders, the tick marking it done without asking, or
    /// the row staying after Mark it done.
    @MainActor
    func testMakeAReminderSeeItInTheTrayAndTickIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")

        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 5), "＋ Reminder should be on Today")
        plus.tap()
        XCTAssertTrue(
            app.staticTexts["NEW REMINDER · JUST ME"].waitForExistence(timeout: 5)
                || app.staticTexts["New reminder · Just me"].exists, "The card should open for Just me")
        let what = app.descendants(matching: .any)
            .matching(NSPredicate(format: "placeholderValue == %@", "What to remember?")).firstMatch
        XCTAssertTrue(what.waitForExistence(timeout: 5))
        what.tap()
        app.typeText("Call the dentist\n")
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Today · ")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5), "The card should show the server's default ping, today")
        attachScreenshot(named: "1-card")

        app.buttons["Save reminder"].tap()
        XCTAssertTrue(app.buttons["Save reminder"].waitForNonExistence(timeout: 10), "Save reminder should close it")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")

        button.tap()
        XCTAssertTrue(app.staticTexts["Call the dentist"].waitForExistence(timeout: 5), "The tray should list it")
        attachScreenshot(named: "2-tray")

        app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Mark done", "Call the dentist"))
            .firstMatch.tap()
        let ask = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Keep your reminder for"))
            .firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "A ping still to come should ask first")
        attachScreenshot(named: "3-keep-it")
        app.buttons["Mark it done"].tap()

        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The count should go to 0")
        XCTAssertFalse(app.staticTexts["Call the dentist"].exists && app.buttons["Mark done"].exists)
        attachScreenshot(named: "4-done")
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
