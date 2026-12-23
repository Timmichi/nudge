import XCTest

/// The question after a new reminder about a friend (Tim, 2026-12-22), against the real API.
final class PromiseQuestionJourneyTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// "Also promise to give it to Sam?": × leaves the reminder alone; Today makes the promise and keeps it. Break: the
    /// question covering the bubble, the + chips not coming back, the faint bubble offered as one to open, or the
    /// promise jumping as it fills in.
    @MainActor
    func testAlsoPromiseIt() throws {
        for look in ["light", "dark"] {
            let app = signIn(look, friend: "Sam")
            remind("Pick up Sam's jersey", app)
            let question = app.staticTexts["Also promise to give it to Sam?"]
            XCTAssertTrue(question.waitForExistence(timeout: 10), "It should ask")
            let faint = app.descendants(matching: .any)["Not promised yet: Give Sam the jersey"].firstMatch
            XCTAssertTrue(faint.waitForExistence(timeout: 5), "The bubble should wait in the sky")
            XCTAssertFalse(app.buttons["New promise"].exists, "The card takes the chips' place")
            attachScreenshot(named: "also-1-asks-\(look)")
            app.buttons["Not now"].tap()
            XCTAssertTrue(question.waitForNonExistence(timeout: 5))
            XCTAssertTrue(faint.waitForNonExistence(timeout: 5), "The bubble should fade away")
            XCTAssertTrue(app.buttons["New reminder"].waitForExistence(timeout: 5), "The chips should come back")
            attachScreenshot(named: "also-2-not-now-\(look)")

            remind("Order a cake for Sam", app)
            XCTAssertTrue(question.waitForExistence(timeout: 10), "A new reminder is asked about too")
            app.buttons["Pick a day"].tap()
            XCTAssertTrue(app.buttons["Another date…"].waitForExistence(timeout: 5))
            attachScreenshot(named: "also-3-pick-a-day-\(look)")
            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.buttons["Another date…"].waitForNonExistence(timeout: 5))
            XCTAssertTrue(question.exists, "Closed with no day, it should still ask")
            let cake = app.descendants(matching: .any)["Not promised yet: Give Sam the cake"].firstMatch
            let before = cake.frame
            app.buttons.matching(identifier: "Today").allElementsBoundByIndex.last {
                $0.isHittable && $0.frame.minY > 400 && $0.frame.minY < app.buttons["Tell Nudge anything"].frame.minY
            }?.tap()
            XCTAssertTrue(app.staticTexts["Promised for today"].waitForExistence(timeout: 10))
            let made = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Give Sam the cake'")).firstMatch
            XCTAssertTrue(made.waitForExistence(timeout: 5), "It should fill in as a promise")
            XCTAssertEqual(made.frame.width, before.width, accuracy: 1, "It shouldn't change size")
            XCTAssertTrue(app.buttons["Reminders, 2 left"].exists, "The reminders stay")
            attachScreenshot(named: "also-4-promised-\(look)")
            app.terminate()
        }
    }

    /// "Make this a promise instead?": Keep as reminder changes nothing; Promise it swaps them, and Undo swaps them
    /// back. Break: both left, or neither.
    @MainActor
    func testPromiseItInstead() throws {
        for look in ["light", "dark"] {
            let app = signIn(look, friend: "Maximiliana")
            remind("Text Maximiliana", app)
            let question = app.staticTexts["Make this a promise instead?"]
            XCTAssertTrue(question.waitForExistence(timeout: 10), "It should ask")
            app.buttons["Keep as reminder"].tap()
            XCTAssertTrue(question.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Reminders, 1 left"].exists, "The reminder stays")

            remind("Call Maximiliana about the birthday dinner on Saturday night", app)
            XCTAssertTrue(question.waitForExistence(timeout: 10))
            attachScreenshot(named: "instead-1-asks-\(look)")
            app.buttons["Promise it"].tap()
            XCTAssertTrue(app.staticTexts["Promised for today"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Reminders, 1 left"].waitForExistence(timeout: 5), "The promise replaces it")
            let promise = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Call Maximiliana'")).firstMatch
            XCTAssertTrue(promise.waitForExistence(timeout: 5), "The promise should be on Today")
            attachScreenshot(named: "instead-2-promised-\(look)")
            app.buttons["Undo"].tap()
            XCTAssertTrue(app.buttons["Reminders, 2 left"].waitForExistence(timeout: 10), "Undo brings it back")
            XCTAssertTrue(promise.waitForNonExistence(timeout: 5), "And takes the promise away")
            attachScreenshot(named: "instead-3-undone-\(look)")
            app.terminate()
        }
    }

    @MainActor
    private func signIn(_ look: String, friend name: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", look]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        XCTAssertTrue(app.buttons["New reminder"].waitForExistence(timeout: 20), "Signing in should land on Today")
        // Today fades in after signing in, so its button can be there before a tap reaches it.
        let deadline = Date.now.addingTimeInterval(20)
        var add: XCUIElement?
        while add == nil && Date.now < deadline {
            add = app.buttons.matching(identifier: "Add a friend").allElementsBoundByIndex.first { $0.isHittable }
        }
        XCTAssertNotNil(add, "Today should offer Add a friend")
        add?.tap()
        XCTAssertTrue(app.textFields["First name"].waitForExistence(timeout: 5))
        app.textFields["First name"].typeText(name + "\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch.tap()
        app.buttons["Add \(name)"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
        app.buttons.matching(identifier: "Today").allElementsBoundByIndex.first { $0.isHittable }?.tap()
        return app
    }

    @MainActor
    private func remind(_ what: String, _ app: XCUIApplication) {
        let plus = app.buttons["New reminder"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up")
        app.typeText(what)
        app.buttons["Save reminder"].tap()
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
