import XCTest

/// The Notes tab through the real app (spec 015, "What you can do" 1 to 3 and 8), run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like SignInJourneyTests. Tags here come from code (names it knows); Nudge's
/// reading call needs the Anthropic key and isn't part of it.
final class NotesJourneyTests: XCTestCase {
    // Break: ＋ Note not opening a blank page, "Saved" never showing, a page left empty leaving a row, a second note the
    // same day landing in the first, a date or tag menu not reaching the server, a line about three clear friends offering
    // Split into lines, or a deleted note not coming back.
    @MainActor
    func testWritingNotes() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        for name in ["Priya", "Noah", "June"] { addFriend(name, app) }

        // The first time, examples show what to write.
        tab(app, "Notes")
        XCTAssertTrue(
            app.buttons.matching(
                NSPredicate(format: "label MATCHES %@", "(Priya|Noah|June) wants to see the sea lions at Pier 39")
            ).firstMatch.waitForExistence(timeout: 10),
            "Examples should show, about your friends")
        attachScreenshot(named: "1-first-time")

        // ＋ Note on Today opens a blank page with the keyboard up. It saves itself, and Done shows it in the list.
        tab(app, "Today")
        newNote(app)
        app.typeText("Priya got the Figma job")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 10), "It should save by itself")
        attachScreenshot(named: "2-saved")
        app.buttons["Done"].tap()
        let job = row("Priya got the Figma job", app)
        XCTAssertTrue(job.waitForExistence(timeout: 10), "Done should show the note in the list")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done should put the keyboard away")

        // A page left empty leaves nothing.
        newNote(app)
        app.buttons["Done"].tap()
        XCTAssertTrue(job.waitForExistence(timeout: 10), "Done should go back to the list")
        XCTAssertFalse(app.buttons["Undo"].exists, "Nothing was written, so nothing was deleted")

        // A second note today is a note of its own, above the first.
        newNote(app)
        app.typeText("Noah has an interview next week\n")
        app.typeText("Dinner with Priya, Noah and June on Friday. June is bringing pie.")
        app.buttons["Done"].tap()
        let dinner = row("Dinner with Priya", app)
        XCTAssertTrue(dinner.waitForExistence(timeout: 10), "The second note should show in the list")
        XCTAssertLessThan(dinner.frame.minY, job.frame.minY, "The newest note should come first")
        attachScreenshot(named: "3-two-notes")

        // On its own page, three friends and two sentences, and it's clear who each is: nothing to split.
        dinner.tap()
        XCTAssertTrue(app.buttons["About June"].waitForExistence(timeout: 10), "The line should show who it's about")
        XCTAssertFalse(app.buttons["Split into lines"].exists, "A line about 3 clear friends has nothing to split")
        attachScreenshot(named: "4-note")
        let undo = app.buttons["Undo"].firstMatch

        // The guessed date: That's right takes the "?" away.
        let week = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Date, Week of' AND label CONTAINS 'not checked'")
        )
        .firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 5), "Next week should read as a guessed week")
        week.tap()
        app.buttons["That's right"].tap()
        XCTAssertTrue(week.waitForNonExistence(timeout: 10), "That's right should take the ? away")

        // Not about Noah on the first line only, then that line's add spot: Me.
        let noah = app.buttons.matching(NSPredicate(format: "label == 'About Noah'"))
        XCTAssertEqual(noah.count, 2, "Each of the two lines names him")
        noah.firstMatch.tap()
        app.buttons["Not about Noah"].tap()
        XCTAssertTrue(noah.element(boundBy: 1).waitForNonExistence(timeout: 10), "Noah should be off that line")
        XCTAssertTrue(noah.firstMatch.exists, "He should stay on the line below")
        app.buttons["Add a tag"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Adding who it's about"].waitForExistence(timeout: 5), "The friend tray")
        app.buttons["Me"].firstMatch.tap()
        app.buttons["Keep it"].tap()
        XCTAssertTrue(app.buttons["About you"].waitForExistence(timeout: 10), "Me should tag the note")
        attachScreenshot(named: "5-tagged")

        // Deleted, it leaves the list; Undo brings it back.
        app.buttons["More"].firstMatch.tap()
        app.buttons["Delete note"].tap()
        XCTAssertTrue(job.waitForExistence(timeout: 10), "Deleting should go back to the list")
        XCTAssertFalse(dinner.exists, "A deleted note should be off the list")
        attachScreenshot(named: "6-deleted")
        undo.tap()
        XCTAssertTrue(dinner.waitForExistence(timeout: 10), "Undo should bring the note back")

        // Swiped left, it stays, with Delete to tap.
        dinner.swipeLeft(velocity: .slow)
        let delete = uncoveredDelete(app)
        XCTAssertNotNil(delete, "A swipe should uncover Delete")
        XCTAssertTrue(dinner.exists, "A swipe alone shouldn't delete it")
        delete?.tap()
        XCTAssertTrue(dinner.waitForNonExistence(timeout: 5), "Delete should take the note off the list")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Delete should offer Undo")
        attachScreenshot(named: "7-swiped")
        undo.tap()
        XCTAssertTrue(dinner.waitForExistence(timeout: 10), "Undo should bring the swiped note back")
    }

    // Four lines of more than one sentence, in the sample notes (no server), where a line that says "He" gets a "Who?".
    // Break: Split into lines on a line about one person or three clear friends, or missing where "he" isn't Priya; or a
    // split with no Undo.
    @MainActor
    func testSplittingALine() {
        let app = XCUIApplication()
        app.launchArguments = ["-notes", "-appearance", "light"]
        app.launch()
        newNote(app)
        app.typeText("Sam got the job. He's also moving to New York. He's running a marathon.\n")
        app.typeText("He got the job! Starts on Monday.\n")
        app.typeText("Priya got the job. He then went to the store.\n")
        app.typeText("Dinner with Priya, Noah and Leo on Friday. Leo is bringing pie.")
        app.buttons["Done"].tap()
        let note = row("Sam got the job", app)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "Done should show the note in the list")
        note.tap()

        let splits = app.buttons.matching(NSPredicate(format: "label == 'Split into lines'"))
        XCTAssertTrue(splits.firstMatch.waitForExistence(timeout: 10), "Priya and a \"Who?\" should offer it")
        XCTAssertTrue(app.buttons["About Leo"].exists, "The last line should show who it's about")
        attachScreenshot(named: "split-offered")
        XCTAssertEqual(splits.count, 1, "Only that line should offer it")

        splits.firstMatch.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "The split should show Undo")
        XCTAssertTrue(splits.firstMatch.waitForNonExistence(timeout: 5), "Its lines have one sentence each")
        attachScreenshot(named: "split-done")
        undo.tap()
        XCTAssertTrue(splits.firstMatch.waitForExistence(timeout: 10), "Undo should put the line back")
    }

    // A long list, in the sample notes (no server). Break: a row keeping every drag for its own swipe, so the list can't
    // scroll, or doing so after a finger that rested on it a moment, short of a hold; a swipe judged by its speed, which
    // is 0 as a slow one sets off; a tap on a note opening it while a Delete is uncovered, instead of only covering it;
    // or a swipe to the right moving the note or eating the next tap.
    @MainActor
    func testScrollingAndSwipingFromANote() {
        let app = XCUIApplication()
        app.launchArguments = ["-notes", "-many", "-appearance", "light"]
        app.launch()
        let note = row("Leo and Sam are moving in", app)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "The sample notes should show")
        let place = note.frame
        XCTAssertLessThan(place.maxY, app.buttons["New note"].firstMatch.frame.minY, "The bar shouldn't cover it")
        let start = note.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        /// A hold lifts the note after half a second.
        let (atOnce, shortOfAHold) = (0.05, 0.35)
        func drag(across: CGFloat = 0, down: CGFloat = 0, speed: XCUIGestureVelocity = .default, after rest: Double) {
            let end = start.withOffset(CGVector(dx: across, dy: down))
            start.press(forDuration: rest, thenDragTo: end, withVelocity: speed, thenHoldForDuration: 0.1)
        }

        for rest in [atOnce, shortOfAHold] {
            drag(down: -150, after: rest)
            XCTAssertLessThan(note.frame.minY, place.minY - 60, "A drag up after \(rest) s should scroll the list")
            drag(down: 300, after: rest)
            XCTAssertEqual(note.frame.minY, place.minY, accuracy: 2, "A drag down should scroll it back to the top")
        }

        let undo = app.buttons["Undo"].firstMatch
        for (speed, rest) in [(XCUIGestureVelocity(150), atOnce), (.fast, atOnce), (.default, shortOfAHold)] {
            drag(across: -260, speed: speed, after: rest)
            let delete = uncoveredDelete(app)
            XCTAssertNotNil(delete, "A swipe should uncover Delete after \(rest) s")
            XCTAssertFalse(undo.exists, "A swipe alone shouldn't delete it, however far")
            attachScreenshot(named: "swiped")
            delete?.tap()
            XCTAssertTrue(undo.waitForExistence(timeout: 10), "Delete should offer Undo")
            attachScreenshot(named: "deleted")
            undo.tap()
            XCTAssertTrue(undo.waitForNonExistence(timeout: 10), "Undo should bring it back")
        }

        let (other, more) = (row("Priya can't eat", app), app.buttons["More"].firstMatch)
        drag(across: -260, after: atOnce)
        XCTAssertNotNil(uncoveredDelete(app), "A swipe should uncover Delete")
        other.tap()
        XCTAssertFalse(more.waitForExistence(timeout: 2), "A tap with a Delete uncovered shouldn't open a note")
        XCTAssertNil(uncoveredDelete(app, within: 0), "It should cover Delete")
        attachScreenshot(named: "covered")
        other.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5), "The next tap should open the note")
        app.buttons["Notes"].firstMatch.tap()
        XCTAssertTrue(more.waitForNonExistence(timeout: 5), "Back should close it")

        note.swipeRight()
        XCTAssertEqual(note.frame.minX, place.minX, accuracy: 1, "A swipe right should do nothing")
        XCTAssertFalse(undo.exists, "A swipe right shouldn't delete it")
        note.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5), "A tap after a swipe right should open it")
    }

    // A note held in the list, in the sample notes. Break: a tap on the lifted note not opening it, or covering its words
    // with the keyboard; Edit opening it without; or Undo putting a deleted note back somewhere else.
    @MainActor
    func testHoldingANote() {
        let app = XCUIApplication()
        app.launchArguments = ["-notes", "-appearance", "light"]
        app.launch()
        let note = row("Leo and Sam are moving in", app)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "The sample notes should show")
        let place = note.frame
        let (more, keyboard) = (app.buttons["More"].firstMatch, app.keyboards.firstMatch)
        func hold(_ note: XCUIElement, _ choice: String) -> XCUIElement {
            note.press(forDuration: 1)
            let button = app.buttons[choice].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), "A held note should offer \(choice)")
            return button
        }

        let edit = hold(note, "Edit")
        // Never tapped here: a simulator shares its clipboard with the Mac it runs on. NoteWordsTests has what it takes.
        XCTAssertTrue(app.buttons["Copy"].exists, "A held note should offer Copy")
        attachScreenshot(named: "held")
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: place.midX, dy: edit.frame.minY - 50)).tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5), "A tap on the lifted note should open it")
        XCTAssertFalse(keyboard.waitForExistence(timeout: 2), "It should open to read")
        app.buttons["Notes"].firstMatch.tap()
        XCTAssertTrue(more.waitForNonExistence(timeout: 5), "Back should close it")

        hold(note, "Edit").tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Edit should open it with the keyboard up")
        app.typeText(" in May")
        app.buttons["Done"].tap()
        let edited = row("moving in together in May", app)
        XCTAssertTrue(edited.waitForExistence(timeout: 10), "Edit should go on after the last word")

        hold(edited, "Delete note").tap()
        XCTAssertTrue(edited.waitForNonExistence(timeout: 5), "It should be off the list")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(edited.waitForExistence(timeout: 10), "Undo should bring it back")
        attachScreenshot(named: "held-undone")
        XCTAssertEqual(edited.frame.minY, place.minY, accuracy: 2, "It should be back in its place")
    }

    /// Opens a blank page from the "New note" on screen: Today's ＋ Note, or the button on Notes.
    @MainActor
    private func newNote(_ app: XCUIApplication) {
        let all = app.buttons.matching(NSPredicate(format: "label == 'New note'"))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 10), "New note should show")
        all.allElementsBoundByIndex.first { $0.isHittable }?.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The page should open ready to type on")
    }

    /// A note in the list, by some of its words.
    @MainActor
    private func row(_ words: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// The Delete a swipe uncovered. XCTest finds every row's, also the covered ones VoiceOver skips.
    @MainActor
    private func uncoveredDelete(_ app: XCUIApplication, within seconds: TimeInterval = 10) -> XCUIElement? {
        let all = app.buttons.matching(NSPredicate(format: "label == 'Delete'"))
        let deadline = Date.now.addingTimeInterval(seconds)
        repeat {
            if let shown = all.allElementsBoundByIndex.first(where: { $0.isHittable }) { return shown }
        } while Date.now < deadline
        return nil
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
