import XCTest

/// Reminders by hand (specs/012-reminders, spec 1 and 4), through the real app against `pnpm dev`: run by hand with the
/// "Nudge Journeys" scheme, like the other journeys. The simulator needs its on-screen keyboard (I/O › Keyboard ›
/// Connect Hardware Keyboard off).
final class ReminderJourneyTests: XCTestCase {
    /// Spec 1 and 4, and design A (Tim, 2026-12-22): ＋ Reminder opens the card with the keyboard up in the
    /// title, Save faint until it has words, the day as Today with "No ping" (a reminder pings only when it has a time),
    /// and Details hidden until "+ Details", which opens without the card growing. A long title wraps while typing with
    /// the keyboard up and Save where it was. "+ Add a ping" opens the ping tray; ✓ puts "Pings you today at …" on the
    /// card. Saved, it's in the tray with the button's count at 1. Its ping is still to come, so ticking it asks "It
    /// still pings you …"; Mark it done takes it out, with the Undo pill, and the count goes to 0. Undo brings it back
    /// into the tray, which stays up, and ＋ Reminder made with the tray up comes back to it, with no ping, on today's
    /// tray (Tim, 2026-12-21). Break: the card opening without the keyboard, a ping made up for a day with no time, the
    /// card jumping or the keyboard dropping on a long title, the ping tray not adding the ping, the tray not reading
    /// Today's reminders, the tick marking it done without asking, the row staying after Mark it done, or Undo or the
    /// card closing the tray.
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
            app.staticTexts["NEW REMINDER"].waitForExistence(timeout: 5) || app.staticTexts["New reminder"].exists,
            "The card should open")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        // Tim, 2026-12-22: the words are the card's big title, as on a new promise, with the cursor in it.
        let title = app.descendants(matching: .any)["sheet-title-field"].firstMatch
        XCTAssertTrue(title.exists, "The words should be the card's title")
        XCTAssertEqual(title.value(forKey: "hasKeyboardFocus") as? Bool, true, "The cursor should be in the title")
        XCTAssertFalse(app.staticTexts["WHAT"].exists, "No WHAT box under the title")
        XCTAssertFalse(app.buttons["Save reminder"].isEnabled, "Save should wait for WHAT to have words")
        XCTAssertTrue(app.buttons["+ Details"].exists, "Details should wait behind + Details")
        let saveAt = app.buttons["Save reminder"].frame.minY
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Due today'")).firstMatch.exists,
            "The card should start on today")
        XCTAssertTrue(app.staticTexts["No ping"].exists, "A day with no time has no ping")

        // Tim's rule for every text field: a long title wraps to 2-3 lines while typing, the keyboard stays, and the
        // card keeps Save where it was.
        let long = "Call the dentist about moving the cleaning to a morning after the holidays, and ask about the bill"
        app.typeText(long)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard should stay up while the title wraps")
        XCTAssertEqual(app.buttons["Save reminder"].frame.minY, saveAt, "A long title shouldn't move Save")
        XCTAssertEqual(title.value as? String, long, "Every word typed should be in the title")
        attachScreenshot(named: "1a-long-title")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: long.count))
        // Pasted words near the 140 limit: all of them land, the card holds, and the keyboard stays.
        let pasted = String((long + ", and bring the new insurance card and the forms they sent last week").prefix(138))
        UIPasteboard.general.string = pasted
        title.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "Holding the title should offer Paste")
        paste.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        let landed = expectation(for: NSPredicate(format: "value == %@", pasted), evaluatedWith: title)
        wait(for: [landed], timeout: 5)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard should stay up after a paste")
        XCTAssertEqual(app.buttons["Save reminder"].frame.minY, saveAt, "A pasted title shouldn't move Save")
        attachScreenshot(named: "1c-pasted-title")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: pasted.count))
        app.typeText("Call the dentist")
        attachScreenshot(named: "1-card")

        // + Add a ping opens the ping tray in the keyboard's place; ✓ keeps the ping it starts on.
        app.buttons["Add a ping"].tap()
        XCTAssertTrue(app.staticTexts["Adding a ping"].waitForExistence(timeout: 5), "The ping tray should open")
        XCTAssertTrue(app.buttons["That day"].exists, "How early should start on That day")
        attachScreenshot(named: "1b-ping-tray")
        tapOnceStill(app.buttons["Keep it"])
        let ping = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pings you today at'")).firstMatch
        XCTAssertTrue(ping.waitForExistence(timeout: 5), "✓ should put the ping on the card")
        XCTAssertTrue(app.buttons["Another ping"].exists, "+ Another ping should stay on the card")

        // + Details opens the field in room the card already had, so Save doesn't move.
        app.buttons["+ Details"].tap()
        app.typeText("Ask about the cleaning")
        XCTAssertEqual(app.buttons["Save reminder"].frame.minY, saveAt, "The card should keep its height")
        app.buttons["Save reminder"].tap()
        XCTAssertTrue(app.buttons["Save reminder"].waitForNonExistence(timeout: 10), "Save should close it")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")

        button.tap()
        XCTAssertTrue(app.buttons["Call the dentist"].waitForExistence(timeout: 5), "The tray should list it")
        attachScreenshot(named: "2-tray")

        app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Mark done", "Call the dentist"))
            .firstMatch.tap()
        let ask = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "It still pings you"))
            .firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "A ping still to come should ask first")
        attachScreenshot(named: "3-keep-it")
        app.buttons["Mark it done"].tap()

        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The count should go to 0")
        XCTAssertFalse(app.buttons["Call the dentist"].exists && app.buttons["Mark done"].exists)
        let tray = app.buttons["Close reminders"]
        XCTAssertTrue(tray.exists, "The tray should stay up under It still pings you")
        attachScreenshot(named: "4-done")

        // Tim, 2026-12-21: Undo with the tray up brings the reminder back into the tray, which stays up.
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "Undo should bring it back")
        XCTAssertTrue(tray.exists, "Undo shouldn't close the tray")
        XCTAssertTrue(app.buttons["Call the dentist"].waitForExistence(timeout: 5), "The tray should list it again")
        attachScreenshot(named: "4b-undone")

        // ＋ Reminder with the tray up: once it's saved, the tray is up again with both.
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk\n")
        XCTAssertTrue(app.buttons["Reminders, 2 left"].waitForExistence(timeout: 10), "Saved, the count should be 2")
        XCTAssertTrue(tray.waitForExistence(timeout: 5), "Back from the card, the tray should be up again")
        XCTAssertTrue(app.buttons["Buy milk"].waitForExistence(timeout: 5), "The tray should list the new one")
        attachScreenshot(named: "4c-back-from-the-card")
        // Buy milk has today and no ping: ticking it asks nothing.
        app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Mark done", "Buy milk")).firstMatch
            .tap()
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "With no ping, it's just done")
    }

    /// Design A: a reminder can ping more than once, each as early as you pick. Break: "The day before" tapped in the
    /// ping tray and ✓ keeping the ping on that day (2026-12-22: the tap's second change undid its first).
    @MainActor
    func testEachPingIsKeptAsEarlyAsPicked() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Due today'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["When is it due?"].waitForExistence(timeout: 5), "The day page should open")
        // A month away, so a week before is still to come.
        app.buttons["Next month"].tap()
        let day = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 1, to: .now))
        let name = day.formatted(.dateTime.month(.wide).day())
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose'")).firstMatch.tap()

        for (choice, sentence) in [
            ("That day", "Pings you that day"), ("The day before", "Pings you the day before"),
            ("A week before", "Pings you a week before"),
        ] {
            let add = app.buttons.matching(NSPredicate(format: "label IN {'Add a ping', 'Another ping'}")).firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5), "The card should offer a ping")
            add.tap()
            let pill = app.buttons[choice]
            XCTAssertTrue(pill.waitForExistence(timeout: 5), "The ping tray should offer \(choice)")
            tapOnceStill(pill)
            XCTAssertTrue(pill.isSelected, "\(choice) should be picked once tapped")
            tapOnceStill(app.buttons["Keep it"])
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", sentence)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "The card should say \(sentence)")
        }
        attachScreenshot(named: "5-three-pings")
    }

    /// Decision 7: iOS asks to send notifications right after the first save that will ping, not at launch; turned
    /// down, the tray says "Notifications are off · Turn on". Needs a phone that was never asked: uninstall Nudge
    /// Staging from the simulator first. Break: the question at launch or never, or the tray not saying they're off.
    @MainActor
    func testIOSAsksAfterTheFirstReminderThatPingsAndTheTraySaysWhenOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let dontAllow = springboard.buttons["Don’t Allow"]
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        XCTAssertFalse(dontAllow.exists, "iOS shouldn't ask before a reminder that pings")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        // Tim, 2026-12-22: a day with no time doesn't ping, so it gets a ping first.
        app.typeText("Call the dentist")
        app.buttons["Add a ping"].tap()
        tapOnceStill(app.buttons["Keep it"])
        app.buttons["Save reminder"].tap()

        XCTAssertTrue(dontAllow.waitForExistence(timeout: 10), "iOS should ask right after the save (uninstall first)")
        attachScreenshot(named: "8-ask")
        dontAllow.tap()
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        XCTAssertTrue(app.buttons["Notifications are off"].waitForExistence(timeout: 5), "The tray should say so")
        attachScreenshot(named: "9-off")
    }

    /// Spec 6 and "Change it in the row": holding a row shows its menu, whose Edit changes the words right in the row
    /// (Tim, 2026-12-22: no full card from the tray). Break: Edit doing nothing or opening the card, Return making a
    /// second reminder rather than changing this one, or the menu missing Make it a promise.
    @MainActor
    func testChangeAReminderFromTheTrayThenDeleteItFromItsMenu() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Call the dentist\n")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        // The pill names it too; once it's gone, the words are the row's alone.
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let row = app.buttons["Call the dentist"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The tray should list it")
        row.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5), "Holding it should show its menu")
        app.buttons["Edit"].tap()
        let words = app.textFields.matching(NSPredicate(format: "value == %@", "Call the dentist")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5), "Edit should put the words in a field in the row")
        XCTAssertFalse(app.buttons["Save reminder"].exists, "Edit shouldn't open the card")
        // At the field's far end, so the cursor lands after the words.
        words.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        app.typeText(" at 4")
        attachScreenshot(named: "5-change")
        app.typeText("\n")
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "Still one reminder, changed")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "The tray should stay open")
        let changed = app.buttons["Call the dentist at 4"]
        XCTAssertTrue(changed.waitForExistence(timeout: 5), "The tray should show the new words")
        changed.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Make it a promise"].waitForExistence(timeout: 5), "Holding it should show its menu")
        attachScreenshot(named: "6-menu")
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "Delete should take it out")
        attachScreenshot(named: "7-deleted")
    }

    /// Tim's pick on the quick reminder board (2026-12-21): tapping a reminder's words in the tray puts the cursor
    /// there, the tray rises above the keyboard, and Return saves the new words with the count unchanged. Tapping who
    /// it's for opens the small tray in the keyboard's place, not the card (Tim, 2026-12-22). Break: the tap opening
    /// the card instead, the keyboard covering the tray, Return losing the words, or the name opening the card.
    @MainActor
    func testChangeTheWordsRightInTheTray() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Water the plants\n")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let words = app.buttons["Water the plants"]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The tray should list it")
        words.tap()
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "Tapping the words should give the keyboard")
        let field = app.textFields.matching(NSPredicate(format: "value == %@", "Water the plants")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The words should be in a field in the row")
        XCTAssertLessThan(
            field.frame.maxY, app.keyboards.firstMatch.frame.minY, "The tray should sit above the keyboard")
        app.typeText(" and the fern")
        // Tim, 2026-12-22: no bar over the keyboard at all, neither More nor Done (the keyboard's own key is "done").
        XCTAssertFalse(app.buttons["More"].exists, "The bar should have no More")
        XCTAssertFalse(
            app.buttons.matching(NSPredicate(format: "label == 'Done'")).firstMatch.exists,
            "No Done should float over the keyboard")
        // Typing on the simulator drops the keyboard for a moment, and the tray with it; it rises again with the keyboard.
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add reminder'")).firstMatch
        let keyboard = app.keyboards.firstMatch
        for _ in 0..<10 where add.frame.maxY >= keyboard.frame.minY { usleep(200_000) }
        XCTAssertLessThan(add.frame.maxY, keyboard.frame.minY, "The tray should sit above the keyboard")
        attachScreenshot(named: "8-change-in-tray")
        app.typeText("\n")
        let changed = app.buttons["Water the plants and the fern"]
        XCTAssertTrue(changed.waitForExistence(timeout: 10), "Return should keep the new words")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return should put the keyboard away")
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "Still one reminder, changed")

        // Again, a second change right after the first.
        changed.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The words should take the keyboard again")
        app.typeText(" today\n")
        XCTAssertTrue(
            app.buttons["Water the plants and the fern today"].waitForExistence(timeout: 10), "Return should save")

        app.buttons["Just me"].tap()
        XCTAssertTrue(
            app.staticTexts["Changing who it's for"].waitForExistence(timeout: 5), "The name should open the small tray"
        )
        XCTAssertFalse(app.staticTexts["Who is it for?"].exists, "The name shouldn't open the card")
        attachScreenshot(named: "9-who")
        app.buttons["Put it back"].tap()
        XCTAssertTrue(app.staticTexts["Changing who it's for"].waitForNonExistence(timeout: 5), "× should close it")

        // Tim's phone, 2026-12-22: typing on until the words wrapped to a second line closed the tray and the
        // keyboard. Break: the row growing a line ending the change or closing the tray.
        app.buttons["Water the plants and the fern today"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The words should take the keyboard again")
        app.typeText(" in the kitchen and the hall upstairs")
        let wrapped = "Water the plants and the fern today in the kitchen and the hall upstairs"
        XCTAssertTrue(
            app.textFields.matching(NSPredicate(format: "value == %@", wrapped)).firstMatch.waitForExistence(
                timeout: 5),
            "The words should still be changing after they wrap")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should stay as they wrap")
        XCTAssertTrue(app.otherElements["reminders-tray"].exists, "The tray should stay open as they wrap")
        attachScreenshot(named: "9b-words-wrapped")
        app.typeText("\n")
        XCTAssertTrue(app.buttons[wrapped].waitForExistence(timeout: 10), "Return should keep the wrapped words")
    }

    /// No friend picker (Tim, 2026-12-22): a friend's name in the words brings their face by itself, the card and the
    /// keyboard staying where they are; × takes it off, and it doesn't come back for the same words. Saved, the tray
    /// names the friend. Break: a face for "same", the day or Save moving as the face appears, × closing the keyboard,
    /// or the face back at the next letter.
    @MainActor
    func testAFriendsFaceAppearsFromTheWords() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Sam", app)
        app.buttons.matching(identifier: "Today").allElementsBoundByIndex.first { $0.isHittable }?.tap()
        tapOnceStill(app.buttons["New reminder"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up")
        let face = app.buttons["Remove Sam"]
        app.typeText("Get the same shirt")
        XCTAssertFalse(face.waitForExistence(timeout: 1), "\"same\" isn't Sam")
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Due today'")).firstMatch
        let before = [day.frame.minY, app.buttons["Save reminder"].frame.minY]
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "the same shirt".count) + "Sam a gift")
        XCTAssertTrue(face.waitForExistence(timeout: 5), "Sam's face should appear by itself")
        XCTAssertEqual([day.frame.minY, app.buttons["Save reminder"].frame.minY], before, "Nothing should move")
        attachScreenshot(named: "face-1-appears")
        face.tap()
        XCTAssertTrue(face.waitForNonExistence(timeout: 5), "One tap on × should take the face off")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "× should leave the keyboard up")
        app.typeText(" soon")
        XCTAssertFalse(face.waitForExistence(timeout: 1), "It shouldn't come back for the same words")
        attachScreenshot(named: "face-2-removed")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Get Sam a gift soon".count))
        // Return straight after the last letter: the name counts though typing never paused.
        app.typeText("Call Sam\n")
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "Return should save it")
        app.buttons["Reminders, 1 left"].tap()
        XCTAssertTrue(app.buttons["Sam"].waitForExistence(timeout: 5), "The tray should say it's about Sam")
        attachScreenshot(named: "face-3-in-the-tray")
    }

    /// From /code-review: a reminder with no details can get some from its menu, in the bubble, with the keyboard; on
    /// the bottom row of a full tray, the bubble stays above the keyboard. Break: no Add details, the bubble opening
    /// without the keyboard or under it, or the details not saved.
    @MainActor
    func testAddDetailsFromTheRowsMenu() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        // Four, so the tray is full and the one without details is its bottom row (soonest first, then by the words).
        for (n, what) in ["Book flights", "Call the dentist", "Pay rent", "Water the plants"].enumerated() {
            plus.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
            app.typeText(what)
            app.buttons["Save reminder"].tap()
            XCTAssertTrue(app.buttons["Reminders, \(n + 1) left"].waitForExistence(timeout: 10), "It should be saved")
        }
        let button = app.buttons["Reminders, 4 left"]
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let row = app.buttons["Water the plants"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The tray should list it")
        XCTAssertFalse(app.buttons["Details"].exists, "With no details, no row has a note mark")
        row.press(forDuration: 1.0)
        let add = app.buttons["Add details"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Its menu should offer details when it has none")
        add.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Add details should give the keyboard")
        app.typeText("The shop on Elm St, next to the bakery, open until 6 PM on weekdays")
        // The tray rises on the keyboard's curve, with the bottom row's bubble above the keyboard too.
        let field = app.textFields["Details"].firstMatch
        let done = app.buttons.matching(NSPredicate(format: "label == 'Done'")).firstMatch
        for _ in 0..<10 where field.frame.maxY > done.frame.minY { usleep(200_000) }
        XCTAssertLessThanOrEqual(
            field.frame.maxY, done.frame.minY, "The details being typed should stay above the keyboard")
        app.buttons.matching(NSPredicate(format: "label == 'Done'")).firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done should put the keyboard away")
        let mark = app.buttons["Details"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "Saved, the row should show its note mark")
        mark.tap()
        let details = "The shop on Elm St, next to the bakery, open until 6 PM on weekdays"
        XCTAssertTrue(
            app.textFields.matching(NSPredicate(format: "value == %@", details)).firstMatch
                .waitForExistence(timeout: 5), "The bubble should hold the new details")

        // Typed in again, a tap beside the bubble, on the tray's glass under its last button, saves and closes too.
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "A tap on the bubble should type in it")
        app.typeText(".")
        for _ in 0..<10 where field.frame.maxY > done.frame.minY { usleep(200_000) }
        let screen = app.frame
        let beside = field.frame.midX > screen.midX ? 30 : screen.width - 30
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: beside, dy: app.buttons["Add reminder"].frame.maxY + 24)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "A tap beside it should close it")
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Its bubble should go")
    }

    /// Details hold up to 2,000 characters, short, wrapped or pasted (QA, 2026-12-22: more than that failed every save
    /// with "Couldn't save"). Pasted past it, they stop at 2,000 and say "0 left", Save stays on screen and works, and
    /// the tray's bubble holds them all above the keyboard. Break: Save pushed off the card by long details, more than
    /// 2,000 kept, or the bubble running off the screen.
    @MainActor
    func testDetailsHoldUpToTheLimit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Call the dentist")
        app.buttons["+ Details"].tap()
        app.typeText("Ask about the cleaning")
        attachScreenshot(named: "20-details-short")
        app.typeText(" and whether they can do a morning after the holidays, and bring my new insurance card")
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "value BEGINSWITH %@", "Ask about the cleaning")
        ).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "The details should be in their field")
        attachScreenshot(named: "21-details-wrapped")

        UIPasteboard.general.string = String(repeating: " Bring the forms they sent.", count: 80)
        field.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "Holding the details should offer Paste")
        paste.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        let left = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '0 '")).firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 5), "At the limit the card should say none are left")
        attachScreenshot(named: "22-details-at-the-limit")
        XCTAssertTrue(left.isHittable, "Long details shouldn't push how many are left under the keyboard")
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Due today'")).firstMatch
        XCTAssertTrue(day.isHittable, "Long details shouldn't push the day under the keyboard")
        app.buttons["keyboard-strip-hide"].tap()
        let save = app.buttons["Save reminder"]
        XCTAssertTrue(save.waitForExistence(timeout: 5) && save.isHittable, "With the keyboard down, Save should show")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "2,000 characters should save")

        app.buttons["Reminders, 1 left"].tap()
        let mark = app.buttons["Details"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "The row should have its note mark")
        mark.tap()
        let bubble = app.textFields["Details"].firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 5), "The bubble should open")
        XCTAssertEqual((bubble.value as? String)?.utf16.count, 2000, "All 2,000 should be there")
        attachScreenshot(named: "23-details-in-bubble-at-the-limit")
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(bubble.frame.minY, screen.minY, "The bubble shouldn't run off the top")
        XCTAssertLessThanOrEqual(bubble.frame.maxY, screen.maxY, "The bubble shouldn't run off the bottom")
    }

    /// Spec 012, "Change it in the row" (Tim, 2026-12-22): a row's details change in their bubble, and its due day and
    /// pings in the small tray in the keyboard's place; the full card never opens from the tray. Break: the bubble only
    /// showing the details, Done losing what was typed, the due day opening the card, or ✓ not moving the reminder.
    @MainActor
    func testChangeTheDetailsAndDueDayRightInTheRow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Read the book")
        app.buttons["+ Details"].tap()
        app.typeText("Chapter 3")
        // A ping, so the row says when it pings (a day alone has none, Tim 2026-12-22). At 11 PM: a longer time, like
        // 10:54 AM, takes the room of the "Just me" tapped below.
        app.buttons["Add a ping"].tap()
        for (wheel, value) in [(2, "PM"), (0, "11"), (1, "00")] {
            app.pickerWheels.element(boundBy: wheel).adjust(toPickerWheelValue: value)
        }
        tapOnceStill(app.buttons["Keep it"])
        app.buttons["Save reminder"].tap()
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        app.buttons["Details"].firstMatch.tap()
        let details = app.textFields["Details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5), "The bubble's details should be a field")
        // At its far end, so the cursor lands after the words.
        details.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Tapping them should give the keyboard")
        app.typeText(", page 40")
        attachScreenshot(named: "10-details-in-bubble")
        app.buttons.matching(NSPredicate(format: "label == 'Done'")).firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done should put the keyboard away")
        app.buttons["Details"].firstMatch.tap()
        XCTAssertTrue(
            app.textFields.matching(NSPredicate(format: "value == %@", "Chapter 3, page 40")).firstMatch
                .waitForExistence(timeout: 10), "Done should keep the new details")
        app.buttons["Close the details"].tap()

        let due = app.buttons["reminder-row-time"].firstMatch
        XCTAssertTrue(due.label.hasPrefix("Due today, Pings "), "The row should show its due day and its ping")
        due.tap()
        let dueTray = app.staticTexts["Due day and pings"]
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "Its due day should open the small tray")
        XCTAssertFalse(app.buttons["Save reminder"].exists, "It shouldn't open the card")
        // From /code-review: going straight from one small tray to the other keeps the tray above it. Break: the
        // tray dropping back down behind the new small tray.
        // By position: the empty day's words, faded out behind the tray, make a plain tap miss the middle of the name.
        app.buttons["Just me"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let who = app.staticTexts["Changing who it's for"]
        XCTAssertTrue(who.waitForExistence(timeout: 5), "Who should open its small tray in place of the due day's")
        let words = app.buttons["Read the book"]
        for _ in 0..<10 where words.frame.maxY >= who.frame.minY { usleep(200_000) }
        XCTAssertLessThan(words.frame.maxY, who.frame.minY, "The tray should stay above the small tray")
        due.tap()
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "The due day's should come back")
        attachScreenshot(named: "11-due-day-in-tray")
        // A ping opens at the same place; its × comes back to the due day, and the row is as it was.
        let was = due.label
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pings you today'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Changing a ping"].waitForExistence(timeout: 5), "The ping should open")
        app.pickerWheels.element(boundBy: 1).swipeUp()
        let shown = expectation(for: NSPredicate(format: "label != %@", was), evaluatedWith: due)
        wait(for: [shown], timeout: 5)
        // Right above the wheel: squeezed on the 13 mini, its hidden top took this tap (films, 2026-12-25).
        tapOnceStill(app.buttons["Pick a day"])
        XCTAssertTrue(app.buttons["Pick a day"].isSelected, "Pick a day should be picked once tapped")
        attachScreenshot(named: "11a-ping-in-tray")
        // The due day's × and ✓ sit right under the ping's: hidden from VoiceOver, still listed for a test.
        tapOnceStill(app.buttons["Put it back"].firstMatch)
        XCTAssertTrue(app.staticTexts["Changing a ping"].waitForNonExistence(timeout: 5), "× should close the ping")
        XCTAssertEqual(due.label, was, "Its × should put the ping back")
        // The month opens over the tiles, taller than the tray; its arrows, above it, still take taps. From the films:
        // it kept the tray's height, and its last week ran off the screen's foot.
        let low = app.buttons["Put it back"].frame.minY
        app.buttons["More days"].tap()
        XCTAssertTrue(app.staticTexts["Changing the due day"].waitForExistence(timeout: 5), "The month should open")
        let close = app.buttons["Put it back"]
        for _ in 0..<10 where close.frame.minY > low - 60 { usleep(200_000) }
        XCTAssertLessThan(close.frame.minY, low - 60, "The tray should rise to fit the month")
        app.buttons["Next month"].tap()
        XCTAssertTrue(app.buttons["Previous month"].isEnabled, "Next month should turn the page")
        attachScreenshot(named: "11b-month-in-tray")
        tapOnceStill(app.buttons["Put it back"])
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "The month's × should come back to the due day")
        tapOnceStill(app.buttons["Put it back"])
        XCTAssertTrue(dueTray.waitForNonExistence(timeout: 5), "× should put the small tray away")

        // Change the day, from its menu: two days on, it leaves today's tray with its ping.
        app.buttons["Read the book"].press(forDuration: 1.0)
        let changeDay = app.buttons["Change the day"]
        XCTAssertTrue(changeDay.waitForExistence(timeout: 5), "Its menu should offer Change the day")
        changeDay.tap()
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "It should open the same small tray")
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", Self.dayName(inDays: 2))).firstMatch.tap()
        let moved = expectation(for: NSPredicate(format: "NOT label BEGINSWITH 'Due today'"), evaluatedWith: due)
        wait(for: [moved], timeout: 5)
        attachScreenshot(named: "11c-another-day-in-tray")
        tapOnceStill(app.buttons["Keep it"])
        XCTAssertTrue(
            app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "✓ should move it to that day, off today")
        // Undo on the pill puts it back in today's tray. Break: the move sent with no action id, or Undo with another.
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "The pill should have Undo")
        undo.tap()
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "Undo should bring it back")
    }

    /// Spec 012, "Smaller rules" (Tim, 2026-12-22): Make it a promise from a reminder's hold menu deletes the reminder
    /// once the promise is made, so nothing waits under Done as if the plan had already happened. Break: the reminder
    /// marked done instead, under "Done · 1".
    @MainActor
    func testMakeItAPromiseDeletesTheReminder() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Today should have New reminder")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Send Sam the photos\n")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let row = app.buttons["Send Sam the photos"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The tray should list it")
        row.press(forDuration: 1.0)
        app.buttons["Make it a promise"].tap()
        XCTAssertTrue(
            app.staticTexts["Tap a face or type a name."].waitForExistence(timeout: 5),
            "The promise card should open on who")
        app.buttons["Noah"].firstMatch.tap()
        app.buttons["keyboard-strip-hide"].tap()
        let promise = app.buttons["Promise it"]
        for _ in 0..<10 where !promise.isHittable { usleep(200_000) }
        promise.tap()
        XCTAssertTrue(promise.waitForNonExistence(timeout: 10), "Promise it should make it")
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The reminder should go")
        XCTAssertFalse(app.buttons["Done, 1"].exists, "Nothing should wait under Done")
        attachScreenshot(named: "after-make-it-a-promise")
    }

    /// Design A (Tim, 2026-12-22): a reminder with a day and no time has no ping, and waits in today's tray with
    /// just its due day and no bell; tapping that opens the small tray, and a ping added there makes the row read "Pings …".
    /// Break: a day-only reminder missing from its day's tray, a bell on one that never pings, or ✓ adding nothing.
    @MainActor
    func testADayOnlyReminderWaitsInTheTrayAndGetsAPingThere() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Water the plants\n")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "With no ping, it should still be in today's tray")
        // "Reminder set", or "Reminder saved" once #895 is in too.
        let pill = app.staticTexts.matching(NSPredicate(format: "label IN {'Reminder set', 'Reminder saved'}"))
        XCTAssertTrue(pill.firstMatch.waitForNonExistence(timeout: 10))
        button.tap()

        let when = app.buttons.matching(identifier: "reminder-row-time").firstMatch
        XCTAssertTrue(when.waitForExistence(timeout: 5), "The row should show its day")
        XCTAssertEqual(when.label, "Due today", "With no ping, the quiet line is just its due day, no bell")
        attachScreenshot(named: "12-day-only-in-tray")
        when.tap()
        let dueTray = app.staticTexts["Due day and pings"]
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "Its due day should open the tray")
        app.buttons["Add a ping"].tap()
        XCTAssertTrue(app.staticTexts["Adding a ping"].waitForExistence(timeout: 5), "Add a ping should open a new one")
        attachScreenshot(named: "13-adding-a-ping-in-tray")
        tapOnceStill(app.buttons["Keep it"].firstMatch)
        XCTAssertTrue(app.staticTexts["Adding a ping"].waitForNonExistence(timeout: 5), "✓ should close the ping")
        tapOnceStill(app.buttons["Keep it"])
        let pinged = expectation(for: NSPredicate(format: "label BEGINSWITH 'Due today, Pings '"), evaluatedWith: when)
        wait(for: [pinged], timeout: 10)
        attachScreenshot(named: "14-pings-in-tray")
    }

    /// Spec 012, "Change it in the row": Undo tapped with "Due day and pings" open closes it, since the day it's on is the
    /// one the reminder is about to leave. Break: the small tray staying open, and ✓ putting a ping on that day.
    /// Between 3 AM and 11 PM, so tonight's ping is still to come.
    @MainActor
    func testUndoClosesTheDueDayTray() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Water the plants")
        // For tomorrow, with a ping tonight: in today's tray, and still there once it's moved to today.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Due today'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["When is it due?"].waitForExistence(timeout: 5), "The day page should open")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        let day = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", tomorrow.formatted(.dateTime.month(.wide).day()))
        ).firstMatch
        if !day.exists { app.buttons["Next month"].tap() }
        day.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose'")).firstMatch.tap()
        let add = app.buttons["Add a ping"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "The card should offer a ping")
        add.tap()
        tapOnceStill(app.buttons["The day before"])
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "11")
        app.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "PM")
        tapOnceStill(app.buttons["Keep it"])
        app.buttons["Save reminder"].tap()
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "Tonight's ping should put it in today's tray")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        app.buttons["Water the plants"].press(forDuration: 1.0)
        tapOnceStill(app.buttons["Change the day"])
        let dueTray = app.staticTexts["Due day and pings"]
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "The small tray should open")
        // The small tray's tile is the lowest with its name: Today's own strip has the day too.
        let today = Date.now.formatted(.dateTime.weekday(.wide))
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", today)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
        tapOnceStill(app.buttons["Keep it"])
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "The pill should have Undo")
        app.buttons.matching(identifier: "reminder-row-time").firstMatch.tap()
        XCTAssertTrue(dueTray.waitForExistence(timeout: 5), "Its due day should open the tray")
        undo.tap()
        XCTAssertTrue(app.buttons["Keep it"].waitForNonExistence(timeout: 5), "Undo should close the small tray")
        let back = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Pings '")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), "Undo should put back tomorrow and tonight's ping")
        attachScreenshot(named: "15-undo-while-picking")
    }

    /// "Thursday" for the day two days from now.
    private static func dayName(inDays days: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        return day.formatted(.dateTime.weekday(.wide))
    }

    /// Spec 8: Remind me instead on a birthday nudge opens the reminder card with its words and friend, and saving it
    /// answers the nudge, which leaves Today; Make it a reminder instead on a later day's promise takes it off the
    /// strip and says it's a reminder now. Break: the card opening empty, the nudge staying on Today after the save, or
    /// the promise only called off.
    @MainActor
    func testRemindMeInsteadAndMakeItAReminderInstead() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        fillTodayWithSamples(app)

        // Noah is late, so Nudge's idea for him is on his own bubble; his birthday keeps one of its own.
        let birthday = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Wish a happy birthday")
        )
        .firstMatch
        XCTAssertTrue(birthday.waitForExistence(timeout: 10), "Today should show the sample birthday nudge")
        sleep(2)
        birthday.tap()
        let instead = app.buttons["Remind me instead"]
        XCTAssertTrue(
            instead.waitForExistence(timeout: 5), "A birthday nudge's sheet should offer Remind me instead")
        instead.tap()
        // The words are the card's title, drawn as words until tapped (Tim, 2026-12-22).
        XCTAssertTrue(
            app.descendants(matching: .any)["title-words"].firstMatch.waitForExistence(timeout: 5)
                && app.descendants(matching: .any)["title-words"].firstMatch.label == "Wish a happy birthday",
            "The card should have the nudge's words")
        attachScreenshot(named: "12-remind-me-instead")
        app.buttons["Save reminder"].tap()
        XCTAssertTrue(birthday.waitForNonExistence(timeout: 10), "Saving should answer the nudge, so it leaves Today")
        attachScreenshot(named: "13-nudge-answered")

        // "Bring some soup" is two days ahead: its pill on the strip, then its card.
        tapDay(inDays: 2, app)
        let soup = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Bring some soup"))
            .firstMatch
        XCTAssertTrue(soup.waitForExistence(timeout: 10), "The strip's day should show Bring some soup")
        sleep(1)
        soup.tap()
        let makeIt = app.buttons["Make it a reminder instead"]
        XCTAssertTrue(
            makeIt.waitForExistence(timeout: 5), "A later day's promise should offer Make it a reminder instead")
        if !makeIt.isHittable { app.swipeUp() }
        makeIt.tap()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Now a reminder"))
                .firstMatch.waitForExistence(timeout: 10), "The pill should say it's a reminder now")
        XCTAssertTrue(soup.waitForNonExistence(timeout: 10), "The promise should leave its day")
        attachScreenshot(named: "14-now-a-reminder")
    }

    /// Spec 7: a promise made by hand reminds you by default: its bubble shows the bell, and its card the Remind me row
    /// with the ping an hour before (6 PM for 7 PM), shown on the New promise card already. Switched off, the bell goes.
    /// Break: a new promise saved without its reminder, the row missing from either card, or the switch not saving.
    @MainActor
    func testAPromiseRemindsYouUntilSwitchedOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today'")).allElementsBoundByIndex
            .first { $0.isHittable }?.tap()
        let plus = app.buttons["New promise"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "＋ Promise should be on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("noa\n")
        app.typeText("Dinner\n")
        XCTAssertTrue(app.textFields["Day"].waitForExistence(timeout: 3))
        app.typeText("tom\n")
        XCTAssertTrue(app.textFields["Time"].waitForExistence(timeout: 3))
        app.typeText("7p\n")
        XCTAssertTrue(
            app.buttons["Reminder at 6 PM"].waitForExistence(timeout: 5),
            "The New promise card should show Remind me with the default, an hour before 7 PM")
        attachScreenshot(named: "18-new-promise")
        app.buttons["Promise it"].tap()
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should make it")

        tapDay(inDays: 1, app)
        let dinner = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Dinner"))
            .firstMatch
        XCTAssertTrue(dinner.waitForExistence(timeout: 10), "Tomorrow should show Dinner")
        sleep(2)
        XCTAssertTrue(dinner.label.contains("reminder on"), "Dinner's bubble should show the bell")
        attachScreenshot(named: "15-bell")

        dinner.tap()
        let ping = app.buttons["Reminder at 6 PM"]
        XCTAssertTrue(ping.waitForExistence(timeout: 5), "The card should show Remind me with its 6 PM ping")
        attachScreenshot(named: "16-remind-me")

        // Tim, 2026-12-20 (option c): a new time moves the reminder by as much, and the card says so, with a way back.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '7 PM'")).firstMatch.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "The time row should open the wheel")
        wheel.adjust(toPickerWheelValue: "8")
        let movedLine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminder moved to'")).firstMatch
        XCTAssertTrue(movedLine.waitForExistence(timeout: 10), "The card should say the reminder moved")
        XCTAssertTrue(app.buttons["Reminder at 7 PM"].exists, "The ping should move with the time")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '8 PM'")).firstMatch.tap()
        sleep(1)
        attachScreenshot(named: "21-moved")
        movedLine.tap()
        XCTAssertTrue(ping.waitForExistence(timeout: 10), "Keep the old time should put 6 PM back")
        XCTAssertTrue(movedLine.waitForNonExistence(timeout: 5), "Kept, the line should go")

        let remindMe = app.switches.matching(NSPredicate(format: "label CONTAINS 'Remind me'")).firstMatch
        remindMe.switches.firstMatch.exists ? remindMe.switches.firstMatch.tap() : remindMe.tap()
        XCTAssertTrue(ping.waitForNonExistence(timeout: 5), "Switched off, the pings should hide")
        attachScreenshot(named: "17-off")
        app.swipeDown(velocity: .fast)
        let quiet = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Dinner' AND NOT (label CONTAINS 'reminder on')")).firstMatch
        XCTAssertTrue(quiet.waitForExistence(timeout: 10), "Switched off and saved, the bell should go")
    }

    /// Spec 7 (Tim, 2026-12-21): on the New promise card, Remind me starts off with no time; adding a time turns it on
    /// an hour before, and removing the time turns it back off. Break: "Gym" with no time pinging at 9 AM unasked, or
    /// the switch not following the time.
    @MainActor
    func testANewPromiseRemindsYouOnlyWithATime() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today'")).allElementsBoundByIndex
            .first { $0.isHittable }?.tap()
        let plus = app.buttons["New promise"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "＋ Promise should be on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("noa\n")
        app.typeText("Gym\n")
        XCTAssertTrue(app.textFields["Day"].waitForExistence(timeout: 3))
        app.typeText("tom\n")
        XCTAssertTrue(app.textFields["Time"].waitForExistence(timeout: 3))
        app.typeText("no\n")
        let remindMe = app.switches.matching(NSPredicate(format: "label CONTAINS 'Remind me'")).firstMatch
        let ping = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminder at'")).firstMatch
        XCTAssertTrue(remindMe.waitForExistence(timeout: 5), "The New promise card should show Remind me")
        XCTAssertEqual(remindMe.value as? String, "0", "With no time, Remind me should start off")
        XCTAssertFalse(ping.exists, "Off, no ping should show")
        attachScreenshot(named: "22-no-time-off")

        // The wheel opens on a time and sets it: Remind me turns on, an hour before it.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add a time'")).firstMatch.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5), "Add a time should open the wheel")
        XCTAssertTrue(ping.waitForExistence(timeout: 5), "With a time, Remind me should turn on with its ping")
        XCTAssertEqual(remindMe.value as? String, "1")
        attachScreenshot(named: "23-time-on")

        app.buttons["Remove the time"].tap()
        XCTAssertTrue(ping.waitForNonExistence(timeout: 5), "Without the time, Remind me should turn back off")
        XCTAssertEqual(remindMe.value as? String, "0")
    }

    /// Spec "Smaller rules": Remind me on "Still want to?", right after calling off today's Basketball with Noah, saves a
    /// reminder for today at once: the pill says when it pings, and the tray lists it. Break: the old "Reminders are
    /// coming soon" pill, or a reminder that isn't in the tray.
    @MainActor
    func testRemindMeAfterACallOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriend("Noah", app)
        fillTodayWithSamples(app)

        let basketball = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Basketball")).firstMatch
        XCTAssertTrue(basketball.waitForExistence(timeout: 10), "Today should show the sample Basketball with Noah")
        sleep(2)
        basketball.tap()
        let cantMakeIt = app.buttons["I can't make it"]
        XCTAssertTrue(cantMakeIt.waitForExistence(timeout: 5), "Today's promise should offer I can't make it")
        if !cantMakeIt.isHittable { app.swipeUp() }
        cantMakeIt.tap()
        let callOff = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Call it off")).firstMatch
        XCTAssertTrue(callOff.waitForExistence(timeout: 5))
        callOff.tap()
        let remindMe = app.buttons["Remind me"]
        XCTAssertTrue(remindMe.waitForExistence(timeout: 10), "Still want to? should follow the call-off")
        attachScreenshot(named: "15-still-want")

        remindMe.tap()
        let pill = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Reminder at ")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "The pill should say when it pings")
        attachScreenshot(named: "16-reminder-at")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        button.tap()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label == %@", "Basketball")).firstMatch
                .waitForExistence(timeout: 5), "The tray should list it")
        attachScreenshot(named: "17-in-the-tray")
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
        XCTAssertNotNil(onScreen, "Should land on Today, with Add a friend")
        onScreen?.tap()
        app.textFields["First name"].typeText(name + "\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add \(name)"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
    }

    /// Tim, 2026-12-22: with a long tray, Undo closed it. The tray grew over the pill under the day strip, its close
    /// button right over Undo. Now it shows four rows and scrolls the rest, and the whole pill stays clear of it.
    /// Break: the tray growing over the pill again.
    @MainActor
    func testALongTrayLeavesUndoInSight() throws {
        checkUndoStaysInSight(notifications: "on")
    }

    /// With notifications off the tray has one more line, "Notifications are off · Turn on", and the rows give up its
    /// height. Run both on a 13 mini and an SE too. Break: the line on top of four whole rows, which put the tray over
    /// the lower half of Undo.
    @MainActor
    func testUndoStaysInSightWithNotificationsOff() throws {
        checkUndoStaysInSight(notifications: "off")
    }

    /// Deletes three of 7 reminders, so 6, 5 and then 4 are left under the pill, and measures the room between the two
    /// each time, and the tray's height before, during and after a pill, which never changes it. Four rows make it 4
    /// points shorter than five or more, so four are measured again once the pill has gone. `notifications` ("on" or
    /// "off") is the test's own, whatever an earlier one told iOS.
    @MainActor
    private func checkUndoStaysInSight(notifications: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light", "--notifications-\(notifications)"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        for (index, what) in [
            "Call the dentist", "Buy milk", "Water the plants", "Pay rent", "Book a haircut",
            "Return the library books", "Order a cake",
        ].enumerated() {
            plus.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
            app.typeText("\(what)\n")
            XCTAssertTrue(app.buttons["Reminders, \(index + 1) left"].waitForExistence(timeout: 10))
        }
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        app.buttons["Reminders, 7 left"].tap()
        let tray = app.descendants(matching: .any)["reminders-tray"]
        let undo = app.buttons["Undo"]

        XCTAssertTrue(app.buttons["Book a haircut"].waitForExistence(timeout: 5), "The tray should list them")
        var room: [Int: CGFloat] = [:]
        // By how many are left, 5 for any more too.
        var heights = [5: [tray.frame.height]]
        // Always the top row, which shows on every phone. The rows go from A to Z.
        for (what, left) in [("Book a haircut", 6), ("Buy milk", 5), ("Call the dentist", 4)] {
            swipeAway(what, leaving: left, in: app)
            attachScreenshot(named: "8-\(left)-left-notifications-\(notifications)")
            room[left] = tray.frame.minY - undo.frame.maxY
            heights[min(left, 5), default: []].append(tray.frame.height)
        }
        XCTAssertEqual(app.buttons["Notifications are off"].exists, notifications == "off")
        XCTAssertTrue(room.values.allSatisfy { $0 > 0 }, "The tray should stay below the Undo pill: \(room)")

        undo.tap()
        XCTAssertTrue(app.buttons["Reminders, 5 left"].waitForExistence(timeout: 10), "Undo should bring it back")
        XCTAssertTrue(app.buttons["Close reminders"].exists, "Undo shouldn't close the tray")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10))
        heights[5, default: []].append(tray.frame.height)
        swipeAway("Call the dentist", leaving: 4, in: app)
        XCTAssertTrue(undo.waitForNonExistence(timeout: 15))
        heights[4, default: []].append(tray.frame.height)
        for same in [heights[5, default: []], heights[4, default: []]] {
            let steady = same.count > 1 && same.allSatisfy { abs($0 - same[0]) < 1 }
            XCTAssertTrue(steady, "A pill shouldn't resize the tray: \(heights)")
        }
    }

    /// Swipes a row of the tray left, which deletes it at once and shows Undo.
    @MainActor
    private func swipeAway(_ what: String, leaving left: Int, in app: XCUIApplication) {
        let row = app.buttons[what]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The tray should list \(what)")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: -0.6, dy: 0.5)))
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 10), "Deleting it should show the Undo pill")
        XCTAssertTrue(app.buttons["Reminders, \(left) left"].waitForExistence(timeout: 5), "Left should delete it")
        XCTAssertFalse(app.buttons["Done, 1"].exists, "A swipe left shouldn't tick it")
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
        app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
    }

    /// Taps a day's pill on Today's strip. "Fri" is also how the Friends tab starts, so that one is left out.
    @MainActor
    private func tapDay(inDays days: Int, _ app: XCUIApplication) {
        let day = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        let name = day.formatted(.dateTime.weekday(.abbreviated))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label != 'Friends'", name))
            .firstMatch.tap()
    }

    /// Taps once `element` has stopped moving: a tap on a tray still sliding in lands where the button was.
    @MainActor
    private func tapOnceStill(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) should be there to tap")
        var before = CGRect.null
        for _ in 0..<20 where before != element.frame {
            before = element.frame
            Thread.sleep(forTimeInterval: 0.2)
        }
        element.tap()
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
