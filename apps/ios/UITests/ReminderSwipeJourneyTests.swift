import XCTest

/// Spec 012 (Tim, 2026-12-22): a swipe never opens anything. Once a row starts sliding, the taps under the finger are
/// cancelled, so a swipe that starts on the words or on the details mark only ticks the reminder.
final class ReminderSwipeJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Break: a swipe that starts on the words putting them in a field with the keyboard, or one that starts on the
    /// details mark opening the bubble, as well as or instead of ticking it; a short pull opening the words; or the row
    /// dropping a tap that comes straight after a pull.
    @MainActor
    func testASwipeOnTheWordsOrTheDetailsMarkOnlyTicksIt() throws {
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
        app.buttons["Save reminder"].tap()
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "It should be saved")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk\n")
        let button = app.buttons["Reminders, 2 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count both")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let words = app.buttons["Buy milk"]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The tray should list it")
        let start = CGPoint(x: words.frame.minX + 20, y: words.frame.midY)
        let pulled = CGPoint(x: start.x + 50, y: start.y)
        quickTouches((start, pulled))
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "A short pull shouldn't open the words")
        // Where the finger let go: on a busy Mac the row can still be drawn there, with the tick circle over `start`.
        quickTouches((start, pulled), (pulled, pulled))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "A tap straight after should open them")
        app.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Return should end the typing")

        swipeRight(from: words.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertFalse(
            app.textFields.matching(NSPredicate(format: "value == %@", "Buy milk")).firstMatch
                .waitForExistence(timeout: 2), "A swipe on the words shouldn't open them to change")
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "The swipe should tick it")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A swipe on the words shouldn't give the keyboard")

        let mark = app.buttons["Details"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "The other row should show its details mark")
        swipeRight(from: mark.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertFalse(
            app.buttons["Close the details"].waitForExistence(timeout: 2),
            "A swipe on the mark shouldn't open the bubble")
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The swipe should tick it")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A swipe on the mark shouldn't give the keyboard")
    }

    /// Tim, 2026-12-22: the pencil at the end of a row's quiet line opens its card, so a swipe that starts on it must
    /// only tick. Break: the swipe opening the card as well as, or instead of, ticking it.
    @MainActor
    func testASwipeOnThePencilOnlyTicksIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk\n")
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder set"].waitForNonExistence(timeout: 10))
        button.tap()

        let pencil = app.buttons["Edit Buy milk"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "The row should have its pencil")
        swipeRight(from: pencil.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertFalse(
            app.buttons["Save reminder"].waitForExistence(timeout: 2), "A swipe on the pencil shouldn't open the card")
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The swipe should tick it")
    }

    /// Spec 012, point 4 (Tim, 2026-12-22): a ticked one moves under "Done · 1", folded; tapped, it shows,
    /// and a swipe right on it brings it back to do. Break: the ticked one leaving the tray, the count still counting
    /// it, or the swipe back doing nothing.
    @MainActor
    func testATickedOneWaitsUnderDoneAndASwipeBringsItBack() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
        app.typeText("Buy milk")
        app.buttons["Save reminder"].tap()
        let button = app.buttons["Reminders, 1 left"]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "The reminders button should count it")
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        button.tap()

        let words = app.buttons["Buy milk"]
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The tray should list it")
        swipeRight(from: words.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        markItDone(app)
        XCTAssertTrue(app.buttons["Reminders, 0 left"].waitForExistence(timeout: 10), "The count should leave it out")
        XCTAssertTrue(app.staticTexts["All done"].exists, "The tray should say they're all done")
        let section = app.buttons["Done, 1"]
        XCTAssertTrue(section.waitForExistence(timeout: 5), "It should wait under Done")
        // The Done pill names it too, for its 6 seconds; then the words are only the row's, folded away.
        XCTAssertTrue(app.staticTexts["Buy milk"].waitForNonExistence(timeout: 10), "Done should start folded")
        section.tap()
        let done = app.staticTexts["Buy milk"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Tapping Done should show it")

        swipeRight(from: done.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 10), "The swipe should bring it back")
        XCTAssertTrue(app.buttons["Buy milk"].waitForExistence(timeout: 5), "It should be with the others again")
        XCTAssertFalse(app.buttons["Done, 1"].exists, "Done should be gone with nothing in it")
    }

    /// Tim, 2026-12-23: "I can't scroll when there are more than four reminders." A drag up or down scrolls the tray
    /// wherever on a row it starts, and ticks nothing; a slow swipe still ticks. Break: a row keeping the drag for its own
    /// swipe, or a swipe judged by its speed, which is 0 as a slow one sets off.
    @MainActor
    func testADragUpOrDownOnARowScrollsALongTray() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20), "Signing in should land on Today")
        let reminders = [
            "Call the dentist", "Buy milk", "Water the plants", "Pay rent", "Book a haircut",
            "Return the library books", "Order a cake",
        ]
        for (index, what) in reminders.enumerated() {
            plus.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up in WHAT")
            app.typeText("\(what)\n")
            XCTAssertTrue(app.buttons["Reminders, \(index + 1) left"].waitForExistence(timeout: 10))
        }
        XCTAssertTrue(app.staticTexts["Reminder saved"].waitForNonExistence(timeout: 10))
        app.buttons["Reminders, 7 left"].tap()
        XCTAssertTrue(app.buttons["Water the plants"].waitForExistence(timeout: 5), "The tray should list them")
        // The fourth from the top: it shows, with room above it for a drag up.
        let rows = reminders.map { app.buttons[$0] }.sorted { $0.frame.minY < $1.frame.minY }
        let words = rows[3]
        XCTAssertTrue(words.isHittable, "The row to drag should show")

        let onTheRow = words.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for (place, start) in [
            ("words", onTheRow),
            (
                "tick box",
                app.buttons.matching(NSPredicate(format: "label == %@ AND value == %@", "Mark done", words.label))
                    .firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            ),
            ("end of the row", onTheRow.withOffset(CGVector(dx: 120, dy: 0))),
        ] {
            let top = words.frame.minY
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)))
            XCTAssertLessThan(words.frame.minY, top - 60, "A drag up on the \(place) should scroll the tray")
            // From a row that shows: the drag up can carry the first one behind the tray's heading, which doesn't scroll.
            let showing = try XCTUnwrap(rows.last(where: \.isHittable), "A row should show after the drag up")
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            showing.press(forDuration: 0.05, thenDragTo: showing.withOffset(CGVector(dx: 0, dy: 200)))
            XCTAssertEqual(words.frame.minY, top, accuracy: 2, "A drag down should scroll it back to the top")
        }
        XCTAssertTrue(app.buttons["Reminders, 7 left"].exists, "Scrolling should tick nothing")

        let slow = words.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        slow.press(
            forDuration: 0, thenDragTo: slow.withOffset(CGVector(dx: 220, dy: 0)),
            withVelocity: XCUIGestureVelocity(200),
            thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["Reminders, 6 left"].waitForExistence(timeout: 10), "A slow swipe should tick it")
    }

    /// Touches sent in one go, each as the one before lifts, however busy the Mac is. XCTest's own taps and drags wait
    /// for the app to be still first, and nothing public skips that, so this calls what they call underneath.
    @MainActor
    private func quickTouches(_ touches: (from: CGPoint, to: CGPoint)...) {
        typealias Down = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Unmanaged<AnyObject>
        typealias Move = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Void
        typealias Lift = @convention(c) (AnyObject, Selector, Double) -> Void
        typealias Send = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Bool
        func call<T>(_ target: AnyObject, _ name: String, as _: T.Type) -> (T, Selector) {
            let selector = NSSelectorFromString(name)
            return (unsafeBitCast(target.method(for: selector), to: T.self), selector)
        }
        func new(_ name: String) -> AnyObject {
            (NSClassFromString(name) as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue()
        }
        let record = new("XCSynthesizedEventRecord")
            .perform(NSSelectorFromString("initWithName:"), with: "touches").takeUnretainedValue()
        for (index, (start, end)) in touches.enumerated() {
            let at = Double(index) * 0.17
            let empty = new("XCPointerEventPath")
            let (down, downName) = call(empty, "initForTouchAtPoint:offset:", as: Down.self)
            let path = down(empty, downName, start, at).takeUnretainedValue()
            let (move, moveName) = call(path, "moveToPoint:atOffset:", as: Move.self)
            for step in 1...8 {
                let part = Double(step) / 8
                let point = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
                move(path, moveName, point, at + 0.1 * part)
            }
            let (lift, liftName) = call(path, "liftUpAtOffset:", as: Lift.self)
            lift(path, liftName, at + 0.12)
            _ = record.perform(NSSelectorFromString("addPointerEventPath:"), with: path)
        }
        let (send, sendName) = call(record, "synthesizeWithError:", as: Send.self)
        XCTAssertTrue(send(record, sendName, nil), "The touches should be sent")
    }

    /// A reminder whose ping is still to come asks first (spec 012): Mark it done.
    @MainActor
    private func markItDone(_ app: XCUIApplication) {
        let done = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mark it done'")).firstMatch
        if done.waitForExistence(timeout: 3) { done.tap() }
    }

    /// A finger's swipe: down, a short hold, then right well past the tick line.
    @MainActor
    private func swipeRight(from start: XCUICoordinate) {
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 0)))
    }
}
