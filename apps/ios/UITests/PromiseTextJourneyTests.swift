import XCTest

/// Typing on a new promise's sheet (text-field sweep, 2026-12-22), through the real app, run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like SheetKeyboardJourneyTests. Where the keyboard matters, the test taps its
/// keys as a person does: `typeText` types as a hardware keyboard, which hides the on-screen one.
final class PromiseTextJourneyTests: XCTestCase {
    /// Break: Details' second line and on typed behind the keyboard, as it grows low on the sheet.
    @MainActor
    func testDetailsStaysAboveTheKeyboardAsItGrows() throws {
        let app = try newPromiseForJane()
        app.descendants(matching: .any)["sheet-title-field"].typeText("Call mom")
        let keyboard = app.keyboards.firstMatch
        app.buttons["keyboard-strip-hide"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5), "The strip's icon should put the keyboard away")
        let details = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Optional'"))
            .firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5), "A new promise shows Details")
        details.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping Details should bring the keyboard up")
        let words = "pick up the jersey from the dry cleaner on main street before the game on saturday"
        tapKeys(app, words + " " + words)
        tapKey(app, "Return")
        tapKeys(app, "bring the cooler")
        sleep(1)
        attachScreenshot(named: "details-typed")
        let typing = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch
        XCTAssertLessThanOrEqual(
            typing.frame.maxY, app.buttons["keyboard-strip-hide"].frame.minY + 1,
            "The line being typed in Details should show above the keyboard")
    }

    /// Break: Details taking more than the server's 2,000 characters, so Promise it fails with "Couldn't save".
    @MainActor
    func testDetailsStopsAtTwoThousand() throws {
        let app = try newPromiseForJane()
        app.descendants(matching: .any)["sheet-title-field"].typeText("Call mom")
        app.buttons["keyboard-strip-hide"].tap()
        let details = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Optional'"))
            .firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5), "A new promise shows Details")
        details.tap()
        details.typeText(String(repeating: "Bring the chairs. ", count: 112))
        sleep(1)
        attachScreenshot(named: "details-full")
        XCTAssertTrue(app.staticTexts["0 characters left"].exists, "Details should stop at 2,000 with 0 left")
        app.buttons["keyboard-strip-hide"].tap()
        app.buttons["Promise it"].tap()
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should save it")
    }

    /// Break: long Details running on under the buttons, where nobody can see it, and taking a tap beside Cancel.
    @MainActor
    func testATapBesideCancelDoesNotReachDetails() throws {
        let app = try newPromiseForJane()
        app.descendants(matching: .any)["sheet-title-field"].typeText("Call mom")
        app.buttons["keyboard-strip-hide"].tap()
        let details = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Optional'"))
            .firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5), "A new promise shows Details")
        details.tap()
        details.typeText(String(repeating: "Bring the chairs. ", count: 60))
        app.buttons["keyboard-strip-hide"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard should go away")
        app.swipeDown(velocity: .slow)
        sleep(1)
        attachScreenshot(named: "details-under-the-buttons")
        let cancel = app.buttons["Cancel"].frame
        let beside = CGPoint(x: details.frame.minX + 40, y: cancel.midY)
        // Its frame stops where it stops showing.
        XCTAssertGreaterThan(
            details.frame.maxY, app.buttons["Promise it"].frame.minY - 40, "Details should reach the buttons here")
        app.coordinate(withNormalizedOffset: .zero).withOffset(.init(dx: beside.x, dy: beside.y)).tap()
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 3), "The tap shouldn't open Details")
    }

    /// Break: an empty line kept under a short title, or the faces covered by a title that wraps (Tim, 2026-12-27: they
    /// move down a line as it wraps, and back up when it's one line again).
    @MainActor
    func testTheCardMakesRoomOnlyAsTheTitleWraps() throws {
        let app = try newPromiseForJane()
        let day = app.buttons["promise-day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5), "The new promise shows its day")
        let title = app.descendants(matching: .any)["sheet-title-field"]
        // The small one under the title: Friends, behind the sheet, has a row for Jane too.
        let face = try XCTUnwrap(
            app.buttons.matching(NSPredicate(format: "label == 'Jane'")).allElementsBoundByIndex
                .first { $0.frame.width < 100 && $0.frame.minY > title.frame.minY }, "Jane's face should show")
        title.typeText("Dinner")
        sleep(1)
        attachScreenshot(named: "title-short")
        let start = day.frame.minY
        let line = title.frame.height
        XCTAssertLessThan(face.frame.minY - title.frame.maxY, 24, "No spare line should show under a short title")

        title.typeText(" with everyone from the league")
        sleep(1)
        attachScreenshot(named: "title-wrapped")
        // A line of the title and the small "4 left" under it.
        XCTAssertGreaterThan(day.frame.minY - start, line * 0.8, "The card should make room for the second line")
        XCTAssertLessThan(day.frame.minY - start, line * 2, "The card should move down about one line")
        let left = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'characters left'")).firstMatch
        XCTAssertGreaterThanOrEqual(left.frame.minY, title.frame.maxY - 1, "What's left should be under the words")
        XCTAssertGreaterThanOrEqual(face.frame.minY, left.frame.maxY - 1, "The words shouldn't cover the faces")

        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30))
        sleep(1)
        XCTAssertEqual(day.frame.minY, start, accuracy: 1, "The card should come back up with the words deleted")
    }

    /// Break: the name typed to find a friend showing the title's "0 left", as if it were the promise's words.
    @MainActor
    func testFindingANameShowsNoCounter() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        let new = app.buttons["New promise"]
        XCTAssertTrue(new.waitForExistence(timeout: 10), "＋ Promise should show on Today")
        new.tap()
        let title = app.descendants(matching: .any)["sheet-title-field"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "＋ Promise should open with Who is it with?")
        sleep(1)
        let day = app.buttons["promise-day"].frame.minY
        title.typeText("Jane and everyone from the Saturday league")
        sleep(1)
        attachScreenshot(named: "finding-a-name")
        let counter = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'characters left'")).firstMatch
        XCTAssertFalse(counter.exists, "Finding a name shouldn't show the title's counter")
        XCTAssertEqual(
            app.buttons["promise-day"].frame.minY, day, accuracy: 1, "The rows should stay put while a name is typed")
    }

    /// Break: at a large text size, the question on two lines drawn over the faces after Return picks a friend.
    @MainActor
    func testALargeQuestionDoesNotCoverTheFaces() throws {
        let app = try launchWithJane()
        app.terminate()
        app.launchArguments = [
            "-appearance", "light", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        tab(app, "Today")
        let new = app.buttons["New promise"]
        XCTAssertTrue(new.waitForExistence(timeout: 10), "＋ Promise should show on Today")
        new.tap()
        let title = app.descendants(matching: .any)["sheet-title-field"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "＋ Promise should open with Who is it with?")
        sleep(1)
        title.typeText("Jan\n")
        sleep(1)
        attachScreenshot(named: "large-question")
        let face = try XCTUnwrap(
            app.buttons.matching(NSPredicate(format: "label == 'Jane'")).allElementsBoundByIndex
                .first { $0.frame.width < 100 && $0.frame.minY > title.frame.minY }, "Jane's face should show")
        XCTAssertGreaterThan(
            face.frame.minY - title.frame.minY, title.frame.height * 1.8, "The faces should be under both lines")
    }

    /// A new promise from Jane's menu, the keyboard on its title.
    @MainActor
    private func newPromiseForJane() throws -> XCUIApplication {
        let app = try launchWithJane()
        app.buttons["Jane"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let title = app.descendants(matching: .any)["sheet-title-field"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The title should have the keyboard")
        sleep(1)
        return app
    }

    @MainActor
    private func launchWithJane() throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        // The empty Today's Add a friend: the one on screen (another can sit off it, behind the frame).
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        try XCTUnwrap(onScreen, "Should land on Today, with Add a friend").tap()
        app.textFields["First name"].typeText("Jane\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jane"].tap()
        XCTAssertTrue(app.buttons["Jane"].waitForExistence(timeout: 10), "Jane should be in the list")
        return app
    }

    /// Taps the on-screen keys for lowercase letters and spaces.
    @MainActor
    private func tapKeys(_ app: XCUIApplication, _ text: String) {
        for character in text { tapKey(app, character == " " ? "space" : String(character)) }
    }

    @MainActor
    private func tapKey(_ app: XCUIApplication, _ name: String) {
        let keyboard = app.keyboards.firstMatch
        var key = keyboard.keys[name]
        if !key.exists { key = keyboard.keys[name.uppercased()] }
        if !key.exists { key = keyboard.buttons[name] }
        if !key.exists { key = keyboard.buttons[name.lowercased()] }
        XCTAssertTrue(key.exists, "The keyboard should have \(name)")
        key.tap()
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
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
