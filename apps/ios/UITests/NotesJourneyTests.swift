import XCTest

/// The Notes tab through the real app (spec 015, "What you can do" 1 to 3 and 8), run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like SignInJourneyTests. Tags here come from code (names it knows); Nudge's
/// reading call needs the Anthropic key and isn't part of it.
final class NotesJourneyTests: XCTestCase {
    // Break: ＋ Note still saying "Notes are coming soon", typing not saved (no tags come back), a date or tag menu
    // not reaching the server, Split into lines with no Undo, or the list not showing what was written today.
    @MainActor
    func testWritingTodaysNote() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        for name in ["Priya", "Noah", "June"] { addFriend(name, app) }
        tab(app, "Today")

        // ＋ Note opens today's page with the keyboard up.
        let note = app.buttons["New note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), "＋ Note should show on Today")
        note.tap()
        // Its day heads it. The day starts at 3 AM.
        let day = Date.now.addingTimeInterval(-3 * 3600)
            .formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(Locale(identifier: "en_US")))
        XCTAssertTrue(app.staticTexts[day].waitForExistence(timeout: 10), "Today's page should be headed \(day)")
        sleep(1)
        app.typeText("Priya got the Figma job, starts Jan 4\n")
        app.typeText("Noah has an interview next week\n")
        app.typeText("Dinner with Priya, Noah and June on Friday. June is bringing pie.")
        let priya = app.buttons["About Priya"].firstMatch
        XCTAssertTrue(priya.waitForExistence(timeout: 10), "Saving should tag Priya by her name")
        attachScreenshot(named: "1-typed")

        // The guessed date: That's right takes the "?" away.
        let week = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Date, Week of' AND label CONTAINS 'not checked'")
        )
        .firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 5), "Next week should read as a guessed week")
        week.tap()
        attachScreenshot(named: "2-date-menu")
        app.buttons["That's right"].tap()
        XCTAssertTrue(week.waitForNonExistence(timeout: 10), "That's right should take the ? away")

        // Not about Noah, then the add spot: Me.
        let interviewNoah = app.buttons.matching(NSPredicate(format: "label == %@", "About Noah")).element(boundBy: 0)
        interviewNoah.tap()
        app.buttons["Not about Noah"].tap()
        let add = app.buttons["Add a tag"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "With Noah removed, the line should show the add spot")
        add.tap()
        XCTAssertTrue(app.staticTexts["Adding who it's about"].waitForExistence(timeout: 5), "The friend tray")
        app.buttons["Me"].firstMatch.tap()
        attachScreenshot(named: "3-who-tray")
        app.buttons["Keep it"].tap()
        XCTAssertTrue(app.buttons["About you"].waitForExistence(timeout: 10), "Me should tag the line")

        // Three people and two sentences: Split into lines, then Undo.
        let split = app.buttons["Split into lines"].firstMatch
        XCTAssertTrue(split.waitForExistence(timeout: 10), "A line about 3 people should offer Split into lines")
        attachScreenshot(named: "4-split-offered")
        split.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "The split should show Undo")
        attachScreenshot(named: "5-split")
        undo.tap()
        XCTAssertTrue(split.waitForExistence(timeout: 10), "Undo should put the line back")

        // Back to the list: today, with its first words.
        app.buttons["Notes"].firstMatch.tap()
        let today = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Priya got the Figma job'")
        )
        .firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "The list should show today's first line")
        attachScreenshot(named: "6-list")
    }

    @MainActor
    private func addFriend(_ name: String, _ app: XCUIApplication) {
        let add = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = add.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        XCTAssertNotNil(onScreen, "Should show Add a friend")
        onScreen?.tap()
        app.textFields["First name"].typeText(name + "\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add \(name)"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
    }

    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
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
