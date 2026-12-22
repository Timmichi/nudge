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
        XCTAssertTrue(app.staticTexts["Monday, Dec 21"].exists || app.textFields.count > 0, "Today's page should open")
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

    // Break: search on Notes finding nothing or opening the wrong day, a friend's page with no way to their lines,
    // search in a friend's lines finding another friend's, or a deleted note that can't come back (Undo, then Settings
    // → Recently deleted → Restore).
    @MainActor
    func testFindingAndDeletingNotes() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        for name in ["Priya", "Noah"] { addFriend(name, app) }
        tab(app, "Today")
        let note = app.buttons["New note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), "＋ Note should show on Today")
        note.tap()
        sleep(1)
        app.typeText("Noah has knee surgery on Tuesday, he's nervous\n")
        app.typeText("Priya got the Figma job, starts Jan 4\n")
        app.typeText("Noah's sister Lena visits in December")
        XCTAssertTrue(app.buttons["About Priya"].firstMatch.waitForExistence(timeout: 10), "The page should save")
        app.buttons["Notes"].firstMatch.tap()

        // Search on Notes: the line, with Open, and a tap opens its page.
        let search = app.buttons["Search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "Notes should have search")
        search.tap()
        app.typeText("knee")
        let found = app.buttons.matching(NSPredicate(format: "label CONTAINS 'knee surgery'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10), "Search should find the knee line")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Figma'")).firstMatch.exists)
        attachScreenshot(named: "1-search")
        found.tap()
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 10), "The day's page should open")
        app.buttons["Notes"].firstMatch.tap()
        // Back on the list, search is still open with its words; Cancel closes it.
        XCTAssertTrue(found.waitForExistence(timeout: 10), "Back should show the search results again")
        sleep(1)
        // Coming back, the field takes the keyboard again and sits under it (the bottom's search, as on Friends): a
        // tap outside puts the keyboard away first.
        app.staticTexts["Notes"].firstMatch.tap()
        sleep(1)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Search"].firstMatch.waitForExistence(timeout: 5), "Cancel should close search")

        // A friend's page: What Nudge knows, then their lines and search within them.
        tab(app, "Friends")
        app.buttons["Noah"].tap()
        let lines = app.buttons["2 lines about Noah"]
        XCTAssertTrue(lines.waitForExistence(timeout: 10), "Noah's page should lead to his 2 lines")
        app.swipeUp()
        attachScreenshot(named: "2-friend-page")
        lines.tap()
        XCTAssertTrue(app.staticTexts["Notes about Noah"].waitForExistence(timeout: 10), "Notes about Noah")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Figma'")).firstMatch.exists)
        attachScreenshot(named: "3-notes-about-noah")
        app.buttons["Search"].firstMatch.tap()
        app.typeText("sister")
        let sister = app.buttons.matching(NSPredicate(format: "label CONTAINS 'sister Lena'")).firstMatch
        XCTAssertTrue(sister.waitForExistence(timeout: 10), "Search should find the sister line")
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'knee surgery'")).firstMatch
                .waitForNonExistence(timeout: 10), "Only lines with sister")
        attachScreenshot(named: "4-search-noah")
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Noah"].firstMatch.tap()
        app.buttons["Friends"].firstMatch.tap()

        // Delete the note, Undo, then delete it and restore it from Settings → Recently deleted.
        tab(app, "Notes")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today, '")).firstMatch.tap()
        deleteNote(app)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 10), "Deleted should offer Undo")
        attachScreenshot(named: "5-deleted")
        app.buttons["Undo"].tap()
        let today = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Noah has knee surgery'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "Undo should bring the note back")
        today.tap()
        deleteNote(app)
        XCTAssertTrue(today.waitForNonExistence(timeout: 10), "The note should leave the list")
        app.buttons.matching(NSPredicate(format: "label == 'Menu'")).allElementsBoundByIndex.first { $0.isHittable }?
            .tap()
        app.buttons["Settings"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recently deleted'")).firstMatch.tap()
        let deleted = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", Self.todayTitle)).firstMatch
        XCTAssertTrue(deleted.waitForExistence(timeout: 10), "Recently deleted should list the note")
        attachScreenshot(named: "6-recently-deleted")
        deleted.tap()
        app.buttons["Restore"].tap()
        XCTAssertTrue(deleted.waitForNonExistence(timeout: 10), "Restore should take it off the list")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        tab(app, "Notes")
        XCTAssertTrue(today.waitForExistence(timeout: 10), "The restored note should be back on the list")
    }

    /// Today's note's title, "Tuesday, Dec 22", as Recently deleted names it. The day starts at 3 AM.
    private static var todayTitle: String {
        let day = Date.now.addingTimeInterval(-3 * 3600)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.dateFormat = "EEEE, MMM d"
        return format.string(from: day)
    }

    @MainActor
    private func deleteNote(_ app: XCUIApplication) {
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "The page should have More")
        more.tap()
        app.buttons["Delete note"].tap()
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
