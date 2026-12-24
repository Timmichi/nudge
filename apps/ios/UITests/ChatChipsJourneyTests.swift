import XCTest

/// ＋ Promise, ＋ Reminder and ＋ Note over the chat's box (spec 010, "Opening and closing"). Run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like the other journeys. The chat comes from `-sample-chat`, so it needs no AI.
final class ChatChipsJourneyTests: XCTestCase {
    /// Each chip closes the chat and opens what it makes, ready to type, and the words in the chat's box are still there
    /// after. Break: a chip that only says it's coming soon, as Reminder and Note did after both were built; the chat
    /// left over the card; the chat's box taking the keyboard back from the note; or the reminders tray left open under
    /// the note (from /code-review).
    @MainActor
    func testEachChipOpensWhatItMakes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        let answer = app.staticTexts["Here's a plan."]
        let keyboard = app.keyboards.firstMatch

        func tapChip(_ name: String) {
            bar.tap()
            XCTAssertTrue(answer.waitForExistence(timeout: 5), "The bar should open the chat")
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "The chat should open with the keyboard")
            Thread.sleep(forTimeInterval: 1)
            let chips = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            chips.first { $0.isHittable }?.tap()
            XCTAssertTrue(answer.waitForNonExistence(timeout: 5), "\(name) should close the chat")
            attachScreenshot(named: name)
        }

        bar.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "The chat should open with the keyboard")
        app.typeText("Dinner Sat")
        app.buttons["Done"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5), "Done should close the chat")

        for (chip, save) in [("New promise", "Promise it"), ("New reminder", "Save reminder")] {
            tapChip(chip)
            XCTAssertTrue(app.buttons[save].waitForExistence(timeout: 5), "\(chip) should open its card")
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "\(chip) should open ready to type")
            // Cancel is under the keyboard.
            app.buttons["Hide keyboard"].firstMatch.tap()
            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.buttons[save].waitForNonExistence(timeout: 5), "Cancel should close the card")
        }

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reminders")).firstMatch.tap()
        let tray = app.buttons["Close reminders"]
        XCTAssertTrue(tray.waitForExistence(timeout: 5), "The reminders button should open the tray")
        tapChip("New note")
        let note = app.textViews.firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "New note should open a blank note")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "New note should open ready to type")
        app.buttons["Done"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 5), "Done should close the empty note")
        XCTAssertFalse(tray.exists, "New note should close the reminders tray, as Today's does")

        tapChip("New note")
        XCTAssertTrue(note.waitForExistence(timeout: 5), "New note should open a blank note")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "New note should open ready to type")
        app.typeText("Noah likes jazz")
        XCTAssertEqual(note.value as? String, "Noah likes jazz", "The words should go in the note")
        app.buttons["Done"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 5), "Done should close the note")
        bar.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Dinner Sat", "The chat's box should keep its words")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
