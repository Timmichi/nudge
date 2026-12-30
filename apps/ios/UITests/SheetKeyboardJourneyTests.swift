import XCTest

/// A sheet's buttons stay where they are, through the real app, run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like FriendsJourneyTests.
///
/// Tim, 2026-12-14, on TestFlight: tapping What on a new promise brought the keyboard up, and "Promise it" and "Cancel"
/// rode up with it onto the fields. Then, 2026-12-15: pinned on the keyboard's top edge, a tap meant for a key pressed
/// them; moved after the fields instead, they jumped every time the keyboard came and went. The rule now: a sheet's
/// buttons stay at its bottom whatever opens above them (a fitted sheet grows upward), and the keyboard covers them.
final class SheetKeyboardJourneyTests: XCTestCase {
    /// The promise card. Break: the buttons riding up with the keyboard, moving into the fields, or moving after the
    /// time or day page.
    @MainActor
    func testThePromiseCardsButtonsNeverMove() throws {
        let app = try launchWithJane()

        // Tim's steps: Friends → Jane → Make a promise.
        app.buttons["Jane"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        // The title, "What will you do?" until typed in: tapping it gives its field the keyboard.
        let what = app.descendants(matching: .any)["title-words"]
        putAwayOpeningKeyboard(app)
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        sleep(1)
        let promise = app.buttons["Promise it"]
        let start = promise.frame
        attachScreenshot(named: "opened")

        // The keyboard covers the buttons where they are; What stays in view above it.
        what.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping the title should bring the keyboard up")
        app.descendants(matching: .any)["sheet-title-field"].typeText("Dinner")
        sleep(1)
        attachScreenshot(named: "keyboard-up")
        assertSame(promise.frame, start, "Promise it shouldn't move when the keyboard comes up")
        XCTAssertGreaterThanOrEqual(promise.frame.minY, keyboard.frame.minY, "The keyboard should cover Promise it")
        XCTAssertFalse(promise.isHittable, "Promise it shouldn't be tappable through the keyboard")
        XCTAssertLessThanOrEqual(
            app.descendants(matching: .any)["sheet-title-field"].frame.maxY, keyboard.frame.minY,
            "What should stay above the keyboard")

        // Dragging the fields down puts the keyboard away; the buttons are where they were.
        // From the day's row: the lock line is below the fold now (New promise fits, I5).
        dragDown(from: app.buttons["promise-day"], in: app)
        XCTAssertTrue(waitUntil { !keyboard.exists }, "Dragging the fields down should put the keyboard away")
        sleep(1)
        assertSame(promise.frame, start, "Promise it should be where it was once the keyboard is gone")
        XCTAssertTrue(promise.isHittable, "Promise it should be tappable once the keyboard is gone")

        // The time page and Back.
        app.buttons["Pick a time"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "Pick a time should open the wheel")
        sleep(1)
        attachScreenshot(named: "time-page")
        app.buttons["sheet-back"].tap()
        XCTAssertTrue(promise.waitForExistence(timeout: 5), "Back should go back to the card")
        sleep(1)
        assertSame(promise.frame, start, "Promise it should be where it was after the time page")

        // The Day page (it took Pick a day's place in #481) and Back.
        app.buttons["promise-day"].tap()
        let back = app.buttons["sheet-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Change should open the Day page")
        attachScreenshot(named: "day-page")
        back.tap()
        XCTAssertTrue(promise.waitForExistence(timeout: 5), "Back should go back to the card")
        sleep(1)
        attachScreenshot(named: "back-from-day-page")
        assertSame(promise.frame, start, "Promise it should be where it was after the Day page")
    }

    /// A sheet with fixed buttons, "We caught up". Break: its buttons moving when a day is picked, or riding up with
    /// the keyboard.
    @MainActor
    func testAFittedSheetsButtonsStayPut() throws {
        let app = try launchWithJane()
        app.buttons["Jane"].press(forDuration: 1)
        app.buttons["We caught up"].tap()
        let field = app.textFields["Optional"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "We caught up should open its sheet")
        // Until the sheet has finished rising.
        sleep(2)
        let save = app.buttons["Pick what you did"]
        let start = save.frame
        attachScreenshot(named: "caught-up-opened")

        // The day before today: the second of the seven.
        let yesterday = app.buttons.matching(
            NSPredicate(
                format: "label == %@",
                Date.now.addingTimeInterval(-86_400).formatted(
                    .dateTime.weekday(.wide).month(.wide).day().locale(Locale(identifier: "en_US"))))
        ).firstMatch
        XCTAssertTrue(yesterday.isHittable, "The days should show")
        yesterday.tap()
        assertSame(save.frame, start, "The main button shouldn't move when a day is picked")

        // The keyboard covers the buttons where they are. iOS lifts a short sheet to full height while the keyboard is
        // up, so the field shows; a floating sheet is drawn a little smaller, so its buttons sit within a few points.
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping the field should bring the keyboard up")
        sleep(1)
        attachScreenshot(named: "caught-up-keyboard-up")
        XCTAssertEqual(save.frame.minY, start.minY, accuracy: 3, "The main button shouldn't ride up with the keyboard")
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY, "The field should stay above the keyboard")
        // Its ✓ key puts the keyboard away.
        field.typeText("\n")
        XCTAssertTrue(waitUntil { !keyboard.exists }, "The keyboard's ✓ should put it away")
        sleep(1)
        attachScreenshot(named: "caught-up-keyboard-down")
        XCTAssertEqual(save.frame.minY, start.minY, accuracy: 3, "The main button should be where it was")
        XCTAssertTrue(app.buttons["Cancel"].isHittable, "Cancel should be tappable once the keyboard is gone")
    }

    /// The strip on the keyboard (Tim, 2026-12-16). Break: no way but a drag to put the keyboard away from Details,
    /// where Return only adds a line, so "Promise it" stays under it.
    @MainActor
    func testTheKeyboardStripShowsTheButtons() throws {
        let app = try launchWithJane()
        app.buttons["Jane"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        // Details is below the fold (New promise fits, I5): swipe the sheet up from its grabber first.
        // The title, "What will you do?" until typed in: tapping it gives its field the keyboard.
        let what = app.descendants(matching: .any)["title-words"]
        putAwayOpeningKeyboard(app)
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: what.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        // Details: the first "Optional" field below its label (Place, further down, is one too). It takes several
        // lines; iOS 26 shows it as a text field, earlier versions as a text view.
        let label = app.staticTexts["Details"]
        XCTAssertTrue(label.waitForExistence(timeout: 5), "Swiping the card up should show Details")
        let kinds = [XCUIElement.ElementType.textField, .textView].map(\.rawValue)
        let fields = app.descendants(matching: .any).matching(
            NSPredicate(format: "placeholderValue == 'Optional' AND elementType IN %@", kinds))
        let details = try XCTUnwrap(
            fields.allElementsBoundByIndex.filter { $0.frame.minY > label.frame.maxY }.min {
                $0.frame.minY < $1.frame.minY
            },
            "Details should have a field under its label")
        details.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping Details should bring the keyboard up")
        details.typeText("Bring the ball\n")
        XCTAssertTrue(keyboard.exists, "Return in Details adds a line; the keyboard stays")
        let hide = app.buttons["keyboard-strip-hide"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "The keyboard should have the strip on its top edge")
        attachScreenshot(named: "keyboard-strip")
        hide.tap()
        XCTAssertTrue(waitUntil { !keyboard.exists }, "The strip's icon should put the keyboard away")
        XCTAssertTrue(app.buttons["Promise it"].isHittable, "Promise it should be tappable once the keyboard is gone")
    }

    /// Edit in place (Tim, 2026-12-16): "Dragging down to close out the keyboard is a cool method, but then … it
    /// condenses everything." Break: a tap outside a field leaving the keyboard up, the strip's icon missing, or the
    /// sheet shrinking back under what was just typed once the keyboard goes, any of the three ways.
    @MainActor
    func testTheKeyboardGoesThreeWaysAndTheSheetKeepsItsHeight() throws {
        let app = try launchWithJane()
        app.buttons["Jane"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        // The title, "What will you do?" until typed in: tapping it gives its field the keyboard.
        let what = app.descendants(matching: .any)["title-words"]
        putAwayOpeningKeyboard(app)
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        sleep(1)
        let keyboard = app.keyboards.firstMatch
        let eyebrow = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'New promise'")).firstMatch
        var top: CGFloat?
        let ways: [(String, () -> Void)] = [
            ("a tap outside", { eyebrow.tap() }),
            ("the strip", { app.buttons["keyboard-strip-hide"].tap() }),
            ("a drag", { self.dragDown(from: app.buttons["promise-day"], in: app) }),
        ]
        for (way, putAway) in ways {
            what.tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping the title should bring the keyboard up")
            sleep(1)
            // Where the sheet's top is while typing: iOS opens it to full height for the keyboard.
            if top == nil { top = eyebrow.frame.minY }
            putAway()
            XCTAssertTrue(waitUntil { !keyboard.exists }, "\(way) should put the keyboard away")
            sleep(1)
            attachScreenshot(named: "keyboard-gone-\(way)")
            XCTAssertEqual(
                eyebrow.frame.minY, try XCTUnwrap(top), accuracy: 3, "The sheet should keep its height after \(way)")
            XCTAssertTrue(app.buttons["Promise it"].isHittable, "Promise it should show after \(way)")
        }
    }

    /// Signs in fresh and adds Jane, landing on Friends with Jane in the list.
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
        // The keyboard covers the sheet's Next; its own "next" key does the same.
        app.textFields["First name"].typeText("Jane\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jane"].tap()
        XCTAssertTrue(app.buttons["Jane"].waitForExistence(timeout: 10), "Jane should be in the list")
        return app
    }

    /// Drags from `element` down to the screen's bottom, through the keyboard, as a thumb puts it away.
    @MainActor
    private func dragDown(from element: XCUIElement, in app: XCUIApplication) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    /// Within 3 points, as for every fitted sheet (`testAFittedSheetsButtonsStayPut`): New promise fits now (I5), and a
    /// fitted sheet floats a little smaller than the screen; iOS lifts it to full height for the keyboard, drawn at
    /// full size, which moves and grows its buttons by about 2 points.
    private func assertSame(_ frame: CGRect, _ start: CGRect, _ message: String) {
        XCTAssertEqual(frame.minY, start.minY, accuracy: 3, message)
        XCTAssertEqual(frame.height, start.height, accuracy: 3, message)
    }

    private func waitUntil(timeout: TimeInterval = 5, _ done: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !done() && Date.now < deadline { usleep(200_000) }
        return done()
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// New promise opens with the keyboard on What when a friend is already on it (spec 014, point 7). This puts it
    /// away with the strip's button, so the test starts from the sheet at rest.
    @MainActor
    private func putAwayOpeningKeyboard(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "New promise should open with the keyboard on What")
        app.buttons["keyboard-strip-hide"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "The strip's button should put the keyboard away")
    }
}
