import XCTest

/// Adding friends through the real app (spec F2, flow 1), run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like SignInJourneyTests.
final class FriendsJourneyTests: XCTestCase {
    // Break: the add sheet not sending, or the list not reading the server again afterwards, leaves the new friend
    // missing from the list; "How close" not filling in a rhythm leaves them without a status line.
    @MainActor
    func testAddingAFriendPutsThemInTheList() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        testSignIn.tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")
        let emptyToday = app.staticTexts[
            "Add a friend and Nudge tells you when it's time to catch up. Your first friend gives you 100 stars."]
        XCTAssertTrue(emptyToday.exists, "The empty Today should say what adding a friend does")

        // The empty Today's button opens Friends with the add sheet.
        addAFriendOnToday(app)
        let name = app.textFields["First name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Add a friend should open the add sheet")
        name.typeText("Noah")
        app.textFields["Optional"].tap()
        app.textFields["Optional"].typeText("Lee")
        attachScreenshot(named: "1-name")
        // The keyboard covers the sheet's Next (spec: a sheet's buttons stay put); its own "next" key does the same.
        app.textFields["Optional"].typeText("\n")

        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        XCTAssertTrue(app.staticTexts["Catch up: every 2 weeks"].exists, "Close friends should fill in every 2 weeks")
        attachScreenshot(named: "2-how-close")
        app.buttons["Add Noah"].tap()

        // A new friend's rhythm counts from today, so every 2 weeks is due in 14 days: Everyone else. The list shows
        // the first name only (specs/003-friends, "Names and contact photo").
        let row = app.buttons["Noah"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The new friend should be in the list")
        let value = row.value as? String
        XCTAssertTrue(
            value?.hasPrefix("Catch up by ") == true && value?.hasSuffix(", Caught up") == true,
            "The row should say when to catch up by, and their tag")

        // Today stays loaded under Friends (spec 009) and reads again after the change: no longer the empty Today.
        // Break: Today kept as it was when you left it, still asking for a first friend.
        tab(app, "Today")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: emptyToday)
        wait(for: [gone], timeout: 10)
        tab(app, "Friends")

        // Search, at the bottom (spec 009), ends with "Add … as a friend", which starts the sheet with what was typed.
        app.buttons["Search"].tap()
        XCTAssertTrue(app.textFields["Search friends"].waitForExistence(timeout: 5), "Search should open its field")
        app.textFields["Search friends"].typeText("Priya")
        let addTyped = app.buttons["Add “Priya” as a friend"]
        XCTAssertTrue(addTyped.waitForExistence(timeout: 5), "Search should end with Add … as a friend")
        attachScreenshot(named: "3-search")
        addTyped.tap()
        XCTAssertEqual(app.textFields["First name"].value as? String, "Priya", "The sheet should start with Priya")
        // Opened from search, the name is filled in and the keyboard stays down, so Next shows.
        app.buttons["Next"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inner circle'")).firstMatch.tap()
        app.buttons["Add Priya"].tap()
        app.buttons["Clear search"].tap()
        XCTAssertTrue(app.buttons["Priya"].waitForExistence(timeout: 10), "Priya should be in the list")
        // The keyboard's search key puts the keyboard away.
        app.keyboards.buttons["search"].tap()
        attachScreenshot(named: "4-list")
    }

    // spec F2, flow 3: hold a row → Take a break folds them at the bottom; End break brings them back; Remove asks
    // first and deletes them. Break: a menu action not reaching the server, or the list not being read again.
    @MainActor
    func testBreakAndRemoveFromTheRowMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Sam\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Good friends'")).firstMatch.tap()
        app.buttons["Add Sam"].tap()

        let sam = app.buttons["Sam"]
        XCTAssertTrue(sam.waitForExistence(timeout: 10), "Sam should be in the list")
        sam.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Take a break"].waitForExistence(timeout: 5), "Holding a row should open its menu")
        attachScreenshot(named: "5-row-menu")
        app.buttons["Take a break"].tap()
        let month = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'A month'")).firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5), "Take a break should ask for how long")
        month.tap()
        attachScreenshot(named: "6-break-sheet")
        app.buttons["Take a break"].firstMatch.tap()

        let fold = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Taking a break'")).firstMatch
        XCTAssertTrue(fold.waitForExistence(timeout: 10), "Sam should be folded under Taking a break")
        XCTAssertFalse(app.buttons["Sam"].exists, "The fold should start closed")
        fold.tap()
        XCTAssertTrue(app.buttons["Sam"].waitForExistence(timeout: 5), "Opening the fold should show Sam")
        attachScreenshot(named: "7-break-fold")

        app.buttons["Sam"].press(forDuration: 1)
        app.buttons["End break"].tap()
        XCTAssertTrue(fold.waitForNonExistence(timeout: 10), "Ending the break should empty the fold")

        app.buttons["Sam"].press(forDuration: 1)
        app.buttons["Remove Sam"].tap()
        XCTAssertTrue(app.buttons["Cancel, keep Sam"].waitForExistence(timeout: 5), "Remove should ask first")
        attachScreenshot(named: "8-remove")
        app.buttons["Remove Sam"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Sam"].waitForNonExistence(timeout: 10), "Sam should be gone")
        XCTAssertTrue(app.staticTexts["Who do you want to keep up with?"].exists, "No friends left: the empty list")
    }

    // specs/003-friends, "A friend's page": tapping a friend opens their page, Rhythm opens the rhythm sheet, and "Nudges
    // a day" there is still what you saved when the page opens again. Break: the row tap not opening the page, Save off
    // when only this changed, or the choice not reaching the server.
    @MainActor
    func testNudgesADayOnTheFriendsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Ana\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add Ana"].tap()

        let ana = app.buttons["Ana"]
        XCTAssertTrue(ana.waitForExistence(timeout: 10), "Ana should be in the list")
        ana.tap()
        let rhythm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rhythm'")).firstMatch
        XCTAssertTrue(rhythm.waitForExistence(timeout: 5), "Tapping a friend should open their page")
        attachScreenshot(named: "8-friend-page")
        rhythm.tap()
        let two = app.buttons["2"]
        XCTAssertTrue(two.waitForExistence(timeout: 5), "Rhythm should open its sheet")
        two.tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(two.waitForNonExistence(timeout: 10), "Save should close the sheet")
        app.buttons["Friends"].firstMatch.tap()
        XCTAssertTrue(ana.waitForExistence(timeout: 5), "Back should go to the list")
        ana.tap()
        XCTAssertTrue(rhythm.waitForExistence(timeout: 5), "The page should open again")
        rhythm.tap()
        XCTAssertTrue(two.waitForExistence(timeout: 5), "Rhythm should open its sheet again")
        let chosen = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: two)
        XCTAssertEqual(XCTWaiter().wait(for: [chosen], timeout: 10), .completed, "Nudges a day should still be 2")
    }

    // specs/019-first-setup, screen 7: "You can change Leo's on Leo's page, next to how often."
    // Break: the row not opening its sheet, a pick not reaching the server, or the page not showing what was saved.
    @MainActor
    func testChangingWhatYoudLikeWithAFriend() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Leo\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add Leo"].tap()

        let leo = app.buttons["Leo"]
        XCTAssertTrue(leo.waitForExistence(timeout: 10), "Leo should be in the list")
        leo.tap()
        let row = app.buttons["What you'd like"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Leo's page should have the row")
        XCTAssertEqual(row.value as? String, "None")
        row.tap()
        let closer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Get closer'")).firstMatch
        XCTAssertTrue(closer.waitForExistence(timeout: 5), "The row should open its sheet")
        closer.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go gently'")).firstMatch.tap()
        attachScreenshot(named: "hopes-sheet")
        app.buttons["Save"].tap()
        XCTAssertTrue(closer.waitForNonExistence(timeout: 10), "Save should close the sheet")
        XCTAssertEqual(row.value as? String, "Get closer, Go gently")
        attachScreenshot(named: "hopes-row")
        XCTAssertGreaterThan(row.frame.height, 60, "The row should grow for its second line")

        // Read from the server again, not from what the page remembers.
        app.launchArguments = []
        app.launch()
        app.buttons["Friends"].firstMatch.tap()
        XCTAssertTrue(leo.waitForExistence(timeout: 10), "Leo should still be in the list")
        leo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Leo's page should open again")
        row.tap()
        XCTAssertTrue(closer.waitForExistence(timeout: 5), "The sheet should open again")
        XCTAssertTrue(closer.isSelected, "Get closer should still be picked")
    }

    // specs/003-friends, "Pronouns": the last row on Add a friend and Edit friend, saved, changed and cleared through the
    // real server. Break: the pick not saved or not read back, a second tap not clearing it, or the sheet jumping when a
    // choice is picked (the board: "The row never changes height").
    @MainActor
    func testPronounsOnAddAndEdit() { pronounsJourney(first: "Noah", last: "Lee") }

    // The same with a name that wraps the sheets' titles.
    @MainActor
    func testPronounsWithALongName() { pronounsJourney(first: "Alexandria-Rose", last: "Montgomery-Whitfield") }

    // Spec 003, "A friend's page": Caught up logs what you did.
    // Break: Save on that sheet taking two taps, or doing nothing.
    @MainActor
    func testCaughtUpSavesInOneTap() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Noah\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Noah"].tap()
        let row = app.buttons["Noah"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Noah should be in the list")
        row.tap()
        let caughtUp = app.buttons["Caught up with them"].firstMatch
        XCTAssertTrue(caughtUp.waitForExistence(timeout: 5), "Tapping a friend should open their page")
        caughtUp.tap()
        let called = app.buttons["Called, 20"].firstMatch
        XCTAssertTrue(called.waitForExistence(timeout: 5), "Caught up should ask what you did")
        called.tap()
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Picking what you did should offer Save")
        // A finger's tap at its middle: the test tool's own tap misses a button that just changed its words.
        save.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 6), "One tap on Save should close the sheet")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "It should say so, with Undo")
        attachScreenshot(named: "caught-up-saved")
    }

    @MainActor
    private func pronounsJourney(first: String, last: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText(first)
        app.textFields["Optional"].tap()
        app.textFields["Optional"].typeText("\(last)\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        attachScreenshot(named: "pronouns-\(first)-add-1-opens")
        app.swipeUp()
        pickEachPronoun(app, footer: "Add \(first)", shots: "pronouns-\(first)-add")
        app.buttons["He/him"].tap()
        app.buttons["Add \(first)"].tap()

        let row = app.buttons[first]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(first) should be in the list")
        row.tap()
        let more = app.buttons["More about \(first)"]
        let edit = app.buttons["Edit \(first)"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "Tapping a friend should open their page")
        more.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "The page's menu should have Edit")
        edit.tap()
        let he = app.buttons["He/him"]
        XCTAssertTrue(he.waitForExistence(timeout: 5), "Edit should have the Pronouns row")
        XCTAssertTrue(he.isSelected, "Edit should show what was picked while adding")
        attachScreenshot(named: "pronouns-\(first)-edit-1-opens")
        app.swipeUp()
        he.tap()
        pickEachPronoun(app, footer: "Save", shots: "pronouns-\(first)-edit")
        app.buttons["Save"].tap()

        XCTAssertTrue(he.waitForNonExistence(timeout: 10), "Save should close the sheet")
        more.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "The page's menu should have Edit")
        edit.tap()
        XCTAssertTrue(he.waitForExistence(timeout: 5), "Edit should open again")
        for choice in ["She/her", "He/him", "They/them"] {
            XCTAssertFalse(app.buttons[choice].isSelected, "\(choice) should be cleared after Save")
        }
    }

    /// Starting and ending with nothing picked: taps each choice, then the last one again to clear it. The row and the
    /// sheet's main button stay where they are throughout.
    @MainActor
    private func pickEachPronoun(_ app: XCUIApplication, footer: String, shots: String) {
        attachScreenshot(named: "\(shots)-2-empty")
        let choices = ["She/her", "He/him", "They/them"]
        let frames = { (choices + [footer]).map { app.buttons[$0].frame } }
        let before = frames()
        for (index, choice) in (choices + ["They/them"]).enumerated() {
            app.buttons[choice].tap()
            attachScreenshot(named: "\(shots)-\(index + 3)-\(index == 3 ? "cleared" : String(choice.prefix(3)))")
            XCTAssertEqual(
                choices.filter { app.buttons[$0].isSelected }, index == 3 ? [] : [choice],
                "Only the tapped choice should be picked, and a second tap should clear it")
            XCTAssertEqual(frames(), before, "Nothing should move when \(choice) is tapped")
        }
    }

    /// Taps the empty Today's "Add a friend" once Today shows. Every tab's page stays loaded (spec 009) and UI tests see
    /// the hidden ones too, so Friends has its own "Add a friend" in the list: this is the one on screen.
    @MainActor
    private func addAFriendOnToday(_ app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = buttons.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        XCTAssertNotNil(onScreen, "Should land on Today, with Add a friend")
        onScreen?.tap()
    }

    /// Taps a tab: the lowest button with its name (Today's day card is called Today too).
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
    }

    // Pushed pages hide the system bar for their round ‹ button, which turned iOS's back swipe off: a swipe from the
    // left edge goes back, from a friend's page and from Settings' own page under it. Break: the back swipe off again
    // (the bar hidden with nothing turning it back on), or the drawer's edge swipe taking it.
    @MainActor
    func testASwipeFromTheLeftEdgeGoesBack() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addAFriendOnToday(app)
        app.textFields["First name"].typeText("Jane\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jane"].tap()

        let jane = app.buttons["Jane"]
        XCTAssertTrue(jane.waitForExistence(timeout: 10), "Jane should be in the list")
        jane.tap()
        let page = app.buttons["More about Jane"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "Tapping a friend should open their page")
        swipeFromTheLeftEdge(app)
        XCTAssertTrue(page.waitForNonExistence(timeout: 5), "The swipe should leave the friend's page")
        XCTAssertTrue(jane.isHittable, "The swipe should land back on Friends")
        XCTAssertFalse(app.buttons["Settings"].exists, "The swipe should go back, not open the drawer")
        attachScreenshot(named: "9-swiped-back")

        // Settings → Recently deleted, two pages deep: each swipe goes back one.
        // Every tab stays loaded, so the menu on screen is the one to tap.
        app.buttons.matching(NSPredicate(format: "label == 'Menu'")).allElementsBoundByIndex.first { $0.isHittable }?
            .tap()
        app.buttons["Settings"].tap()
        let deleted = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recently deleted'")).firstMatch
        XCTAssertTrue(deleted.waitForExistence(timeout: 5), "Settings should open")
        deleted.tap()
        let kept = app.staticTexts["Kept for 30 days, then deleted for good."]
        XCTAssertTrue(kept.waitForExistence(timeout: 5), "Recently deleted should open")
        swipeFromTheLeftEdge(app)
        XCTAssertTrue(kept.waitForNonExistence(timeout: 5), "The swipe should leave Recently deleted")
        XCTAssertTrue(deleted.isHittable, "The swipe should land back on Settings")
        swipeFromTheLeftEdge(app)
        XCTAssertTrue(deleted.waitForNonExistence(timeout: 5), "The second swipe should leave Settings")
        XCTAssertTrue(jane.isHittable, "The second swipe should land back on Friends")
    }

    /// A swipe in from the screen's left edge, most of the way across, as a thumb does.
    @MainActor
    private func swipeFromTheLeftEdge(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 1, dy: 0))
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 280, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.05)
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        // Lets a tapped button's highlight fade, so the screenshot shows the chosen answer as it stays.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
