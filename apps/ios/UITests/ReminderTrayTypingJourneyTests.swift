import XCTest

/// Spec 012, "Change it in the row" (Tim, 2026-12-22): no Done bar floats over the keyboard while a row's words change;
/// Return or a tap outside the row saves them, and the tray stays open. Each row's pencil opens its whole card over the
/// tray. From the text-field sweep: the tray keeps its height, words stay put as they wrap, a paste stops at 140, and
/// long details scroll. Run by hand with the "Nudge Journeys" scheme against `pnpm dev`,
/// with the simulator's on-screen keyboard.
final class ReminderTrayTypingJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Break: the Done bar coming back; Return, a tap on the page or leaving the app losing the words; that tap closing
    /// the tray; or the pencil sliding off the row or under its words.
    @MainActor
    func testShortAndLongWordsSaveWithReturnOrATapOutside() throws {
        let app = signedIn()
        make(app, ["Call Mom", "Water the plants"])
        app.buttons["Reminders, 2 left"].tap()

        // Short: Return saves, no Done bar.
        let short = app.buttons["Call Mom"]
        XCTAssertTrue(short.waitForExistence(timeout: 5), "The tray should list it")
        checkPencil(app, of: "Call Mom")
        short.tap()
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "Tapping the words should give the keyboard")
        XCTAssertFalse(doneBar(app).exists, "No Done should float over the keyboard")
        app.typeText(" tonight")
        attachScreenshot(named: "1-short")
        app.typeText("\n")
        XCTAssertTrue(app.buttons["Call Mom tonight"].waitForExistence(timeout: 10), "Return should save the words")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return should put the keyboard away")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "The tray should stay open")

        // Long, onto three lines.
        app.buttons["Water the plants"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let more = " in the kitchen and the big fern by the window before we go away"
        for key in more { tapKey(app, key) }
        XCTAssertFalse(doneBar(app).exists, "No Done should float over the keyboard")
        let long = "Water the plants" + more
        let field = app.textFields.matching(NSPredicate(format: "value == %@", long)).firstMatch
        XCTAssertTrue(field.exists, "Every key typed should be in the field")
        XCTAssertGreaterThan(field.frame.height, 50, "The words should wrap onto three lines")
        attachScreenshot(named: "2-long-wrapping")

        // Away to the Home Screen and back while typing: the words are still there.
        XCUIDevice.shared.press(.home)
        app.activate()
        let kept = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR value == %@", long, long))
        XCTAssertTrue(kept.firstMatch.waitForExistence(timeout: 10), "Leaving the app shouldn't lose the words")
        if !app.keyboards.firstMatch.exists { button(app, long).tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))

        // A tap on the page above saves them and leaves the tray open.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "A tap outside should end typing")
        XCTAssertTrue(button(app, long).waitForExistence(timeout: 10), "A tap outside should save the words")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "A tap outside while typing shouldn't close the tray")
        checkPencil(app, of: long)
        attachScreenshot(named: "3-long-saved")
    }

    /// Break: the pencil opening the words in the row instead of the card, the card opening without the reminder's
    /// words, or the tray closed once the card is.
    @MainActor
    func testThePencilOpensTheCardOverTheTray() throws {
        let app = signedIn()
        make(app, ["Call Mom"])
        app.buttons["Reminders, 1 left"].tap()
        let pencil = app.buttons["Edit Call Mom"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "The row should have its pencil")

        pencil.tap()
        XCTAssertTrue(app.buttons["Save reminder"].waitForExistence(timeout: 5), "The pencil should open the card")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", "Call Mom")).firstMatch
                .exists, "The card should have the reminder's words")
        attachScreenshot(named: "5-card")
        // Down off the card: nothing changed, so it closes without asking.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(app.buttons["Save reminder"].waitForNonExistence(timeout: 5), "The card should close")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "The tray should still be open")
        XCTAssertTrue(app.buttons["Call Mom"].exists, "The tray should still list it")

        // Straight from typing: the words are saved first, and the card opens with them.
        app.buttons["Call Mom"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText(" tonight")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit Call Mom'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Save reminder"].waitForExistence(timeout: 10), "The card should open once saved")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", "Call Mom tonight")).firstMatch
                .exists, "The card should have the words just typed")
    }

    /// From /code-review. Break: a tap on Done · N or on a done row while words are typed neither saving them nor
    /// putting the keyboard away.
    @MainActor
    func testATapUnderDoneSavesTheWords() throws {
        let app = signedIn()
        make(app, ["Call Mom", "Gym"])
        app.buttons["Reminders, 2 left"].tap()
        let box = app.buttons.matching(NSPredicate(format: "label == 'Mark done' AND value == 'Gym'")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5), "The row should have its box")
        box.tap()
        // Its ping is still to come, so it asks first.
        let anyway = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mark it done'")).firstMatch
        if anyway.waitForExistence(timeout: 3) { anyway.tap() }
        let done = app.buttons["Done, 1"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), "The ticked one should wait under Done")
        // The Done pill names it too, for its 6 seconds; then the words are only the row's.
        XCTAssertTrue(app.staticTexts["Gym"].waitForNonExistence(timeout: 10), "Done should start folded")

        app.buttons["Call Mom"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText(" tonight")
        done.tap()
        XCTAssertTrue(app.buttons["Call Mom tonight"].waitForExistence(timeout: 10), "Done · 1 should save the words")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard should go")

        app.buttons["Call Mom tonight"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText(" at 8")
        app.staticTexts["Gym"].tap()
        XCTAssertTrue(app.buttons["Call Mom tonight at 8"].waitForExistence(timeout: 10), "A done row should save them")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard should go")
    }

    /// Break: the tray growing to four rows' height while its one row's words are typed.
    @MainActor
    func testOneRowKeepsTheTraysHeightWhileTyping() throws {
        let app = signedIn()
        make(app, ["Call Mom"])
        app.buttons["Reminders, 1 left"].tap()
        XCTAssertTrue(app.buttons["Call Mom"].waitForExistence(timeout: 5), "The tray should list it")
        let height = rowsHeight(app)
        app.buttons["Call Mom"].tap()
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "Tapping the words should give the keyboard")
        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertEqual(rowsHeight(app), height, accuracy: 2, "The tray should keep its height while typing")
        app.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return should put the keyboard away")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "The tray should stay open")
    }

    /// Break: typing onto a new line dropping the keyboard, closing the tray or moving the line being typed; or a paste
    /// showing more than the 140 characters that are saved.
    @MainActor
    func testLongWordsWrapInPlaceAndAPasteStopsAt140() throws {
        let app = signedIn()
        make(app, ["Gym", "Water the plants"])
        app.buttons["Reminders, 2 left"].tap()

        // Key by key, as a person types: XCUI's typeText hides the simulator's keyboard for a moment.
        XCTAssertTrue(app.buttons["Water the plants"].waitForExistence(timeout: 5), "The tray should list it")
        app.buttons["Water the plants"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let more = " in the kitchen and the big fern by the window before we go away"
        let typing = app.textFields.matching(NSPredicate(format: "value BEGINSWITH 'Water the plants'")).firstMatch
        let bottom = typing.frame.maxY
        var lines = typing.frame.height
        for key in more {
            tapKey(app, key)
            XCTAssertTrue(app.keyboards.firstMatch.exists, "Typing onto a new line should keep the keyboard")
            XCTAssertTrue(app.buttons["Close reminders"].exists, "Typing onto a new line should keep the tray open")
            XCTAssertEqual(typing.frame.maxY, bottom, accuracy: 2, "The line being typed shouldn't move as it wraps")
            if typing.frame.height > lines + 2 {
                lines = typing.frame.height
                attachScreenshot(named: "2-wrapped-to-\(Int(lines))")
            }
        }
        let long = "Water the plants" + more
        XCTAssertGreaterThan(typing.frame.height, 50, "The words should wrap onto three lines")
        app.typeText("\n")
        XCTAssertTrue(button(app, long).waitForExistence(timeout: 10), "Return should save every key typed")

        // A paste near the limit: kept to 140, on one line.
        let pasted = String(repeating: "Pack the blue bag for the trip, ", count: 5)
        app.buttons["Gym"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let gym = app.textFields.matching(NSPredicate(format: "value == %@", "Gym")).firstMatch
        // The field offers Paste only with words on the clipboard, and a new simulator has none.
        UIPasteboard.general.string = pasted
        gym.press(forDuration: 1.0)
        let selectAll = app.menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 3) { selectAll.tap() }
        // Selected, the menu shows again with Paste; a tap on the selection brings it back if it went.
        if !app.menuItems["Paste"].waitForExistence(timeout: 2) { gym.tap() }
        XCTAssertTrue(app.menuItems["Paste"].waitForExistence(timeout: 5), "The field should offer Paste")
        // Set again just before, as the simulator takes the Mac's clipboard whenever it changes.
        UIPasteboard.general.string = pasted
        app.menuItems["Paste"].tap()
        let fitted = String(pasted.prefix(140))
        XCTAssertTrue(
            app.textFields.matching(NSPredicate(format: "value == %@", fitted)).firstMatch.waitForExistence(timeout: 5),
            "A paste should stop at 140 characters")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "A long paste should keep the keyboard")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "A long paste should keep the tray open")
        attachScreenshot(named: "4-pasted")
        app.typeText("\n")
        let saved = fitted.trimmingCharacters(in: .whitespaces)
        XCTAssertTrue(button(app, saved).waitForExistence(timeout: 10), "Return should save the pasted words")
        checkPencil(app, of: saved)
    }

    /// Break: the tray sent off the top of the screen as the keyboard rises, long details running under it, or off the
    /// bottom, over the tabs, when the bubble is opened again (the text-field sweep, 2026-12-22).
    @MainActor
    func testLongDetailsScrollInsideTheirBubble() throws {
        let app = signedIn()
        app.buttons["New reminder"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("Call Mom")
        app.buttons["+ Details"].tap()
        app.typeText("Ask about Christmas")
        app.buttons["Save reminder"].tap()
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Reminder set"].waitForNonExistence(timeout: 10))
        app.buttons["Reminders, 1 left"].tap()

        app.buttons["Details"].firstMatch.tap()
        let details = app.textViews["Details"].exists ? app.textViews["Details"] : app.textFields["Details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5), "The note mark should open the bubble")
        details.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Tapping the details should type in them")
        // About ten lines' worth.
        app.typeText(" " + String(repeating: "Bring the photo album and the blue scarf. ", count: 8))
        Thread.sleep(forTimeInterval: 1.0)
        attachScreenshot(named: "6-long-details-typing")
        XCTAssertLessThan(
            details.frame.maxY, app.keyboards.firstMatch.frame.minY, "Long details should stay above the keyboard")
        XCTAssertLessThan(details.frame.height, 150, "Long details should scroll inside the bubble")
        XCTAssertGreaterThan(
            app.buttons["Close reminders"].frame.minY, 60, "The tray should stay on screen while details are typed")

        app.buttons.matching(NSPredicate(format: "label == 'Done'")).firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Details"].firstMatch.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 5), "The note mark should open the bubble again")
        attachScreenshot(named: "7-long-details-shown")
        let tabs = app.buttons.matching(NSPredicate(format: "label == 'Coming up'")).firstMatch
        XCTAssertLessThan(details.frame.maxY, tabs.frame.minY, "Long details shouldn't run over the tabs")
    }

    /// One key on the on-screen keyboard, as a finger taps it.
    @MainActor
    private func tapKey(_ app: XCUIApplication, _ character: Character) {
        let keyboard = app.keyboards.firstMatch
        let name = character == " " ? "space" : String(character)
        var key = keyboard.keys[name]
        if !key.exists { key = keyboard.keys[name.uppercased()] }
        if !key.exists && character == " " { key = keyboard.buttons["space"] }
        key.tap()
    }

    @MainActor
    private func signedIn() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(app.buttons["New reminder"].waitForExistence(timeout: 20), "Signing in should land on Today")
        return app
    }

    /// Each with ＋ Reminder and Return, then the pill gone, so the words are only the rows'.
    @MainActor
    private func make(_ app: XCUIApplication, _ reminders: [String]) {
        for (index, what) in reminders.enumerated() {
            app.buttons["New reminder"].tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
            app.typeText("\(what)\n")
            // Return now and then lands with the keyboard's suggestion instead of saving: once more then.
            if !app.buttons["Save reminder"].waitForNonExistence(timeout: 3) { app.typeText("\n") }
            XCTAssertTrue(app.buttons["Reminders, \(index + 1) left"].waitForExistence(timeout: 10))
        }
        XCTAssertTrue(app.staticTexts["Reminder set"].waitForNonExistence(timeout: 10))
    }

    /// The pencil is under the words, on the quiet line, and inside the tray.
    @MainActor
    private func checkPencil(_ app: XCUIApplication, of what: String) {
        let pencil = button(app, "Edit \(what)")
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "The row should have its pencil")
        let words = button(app, what).frame
        let tray = app.descendants(matching: .any)["reminders-tray"].frame
        XCTAssertGreaterThan(pencil.frame.midY, words.maxY - 6, "The pencil should sit under the words")
        XCTAssertLessThanOrEqual(pencil.frame.maxX, tray.maxX, "The pencil should stay inside the tray")
    }

    /// By its whole label: XCUI refuses a plain query over 128 characters.
    @MainActor
    private func button(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// From the tray's close button down to Add reminder: the height its rows take, as drawn. (The tray's own frame,
    /// as XCUI reads it, counts the keyboard's room while typing.)
    @MainActor
    private func rowsHeight(_ app: XCUIApplication) -> CGFloat {
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add reminder'")).firstMatch
        return add.frame.minY - app.buttons["Close reminders"].frame.maxY
    }

    /// The bar's Done (the keyboard's own key is "done", lower case).
    @MainActor
    private func doneBar(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == 'Done'")).firstMatch
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
