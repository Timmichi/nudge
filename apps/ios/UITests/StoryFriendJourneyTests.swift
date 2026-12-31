import XCTest

/// The story's screens after the talk (specs/019-first-setup): hopes, Nudge's help and one friend. Run by hand with the
/// "Nudge Journeys" scheme; it needs no server.
final class StoryFriendJourneyTests: XCTestCase {
    /// Break: a typed name doesn't go on, or a very long one breaks the first bubble's screen.
    @MainActor
    func testATypedFriendGetsTheFirstBubble() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-friend"]
        app.launch()

        XCTAssertTrue(app.staticTexts["You were thinking of a friend. Who?"].waitForExistence(timeout: 10))
        sleep(1)
        picture("1 who", of: app)
        tap(app.buttons["Type a name"])
        type("Christopher-Alexander Montgomery-Fitzgerald the Third Junio", in: app)
        picture("2 long name", of: app)
        tap(app.buttons["Next"])
        XCTAssertTrue(app.staticTexts["Your first bubble."].waitForExistence(timeout: 5))
        sleep(2)
        picture("3 long bubble", of: app)
    }

    /// Break: the text never reaches Messages, coming back doesn't show the bubble to pop, the light moment gets
    /// stuck, a long line in the box scrolls sideways, or what you hope for doesn't show in what Nudge suggests with Leo.
    @MainActor
    func testATextToLeoLightsThemUp() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-friend"]
        app.launch()
        tap(app.buttons["Type a name"])
        type("Leo", in: app)
        tap(app.buttons["Next"])

        XCTAssertTrue(app.staticTexts["Your first bubble."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Text Leo. Any words will do."].exists)
        sleep(2)
        picture("10 bubble", of: app)
        tap(app.buttons["Need an idea?"])
        XCTAssertTrue(app.staticTexts["What made you think of Leo?"].waitForExistence(timeout: 5))
        tap(app.buttons["Another idea"])
        XCTAssertTrue(app.staticTexts["What did you and Leo last laugh about?"].waitForExistence(timeout: 5))
        picture("11 idea", of: app)
        tap(app.buttons["Leo has something coming up"])
        let what = app.textFields["What is it?"]
        XCTAssertTrue(what.waitForExistence(timeout: 5))
        sleep(1)
        picture("12 coming up", of: app)
        what.tap()
        let oneLine = what.frame.height
        what.typeText("the wedding of two old roommates from college")
        XCTAssertGreaterThan(
            what.frame.height, oneLine * 1.5, "Long words go on a new line, so the start stays in view")
        what.typeText("\n")
        sleep(1)
        picture("13 when is it", of: app)
        tap(app.buttons["Tomorrow"])
        XCTAssertTrue(
            app.staticTexts["What do you want to ask Leo about what's coming up?"].waitForExistence(timeout: 5))
        sleep(1)
        picture("14 question about it", of: app)
        tap(app.buttons["Not now"])
        sleep(1)
        picture("15 when", of: app)
        // With the largest text it starts under "No thanks".
        app.swipeUp()
        tap(app.buttons["Pick a time"])
        sleep(1)
        picture("16 pick a time", of: app)
        // A sheet at its full height takes one swipe to shrink and another to close.
        let sheet = app.staticTexts["Pick a time"]
        for _ in 1...3 where sheet.exists {
            app.swipeDown(velocity: .fast)
            _ = sheet.waitForNonExistence(timeout: 2)
        }
        XCTAssertFalse(sheet.exists)

        // From 10 PM to 8 AM the first button is the reminder.
        let send = app.buttons["Text Leo"]
        tap(send.waitForExistence(timeout: 3) ? send : app.buttons["Text now"])
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        XCTAssertTrue(messages.wait(for: .runningForeground, timeout: 10))
        app.activate()
        XCTAssertTrue(app.staticTexts["Pop it once it's sent."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Not yet"].exists)
        sleep(1)
        picture("17 pop it", of: app)
        tap(app.buttons["Pop the bubble"])
        XCTAssertTrue(app.staticTexts["Leo's light is on."].waitForExistence(timeout: 5))
        sleep(1)
        picture("18 lit", of: app)
        tap(app.buttons["Tap to go on"])
        let keep = app.buttons["Keep it lit"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        sleep(1)
        picture("19 stars", of: app)
        keep.tap()

        XCTAssertTrue(app.staticTexts["What are you hoping for?"].waitForExistence(timeout: 5))
        tap(app.buttons["Get closer to my closest friends"])
        picture("20 hopes", of: app)
        tap(app.buttons["Next"])
        XCTAssertTrue(app.staticTexts["What would you like with Leo?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["A nudge about every 2 weeks"].waitForExistence(timeout: 5))
        picture("21 care", of: app)
        tap(app.buttons["Change how often"])
        sleep(1)
        picture("22 how often", of: app)
        tap(app.buttons["Every week"])
        XCTAssertTrue(app.staticTexts["A nudge about every week"].waitForExistence(timeout: 5))
        tap(app.buttons["Next"])
        XCTAssertTrue(app.buttons["Sign in with Apple"].waitForExistence(timeout: 5))
        sleep(1)
        picture("23 sign in", of: app)
        tap(app.buttons["Sign in with Apple"])
        XCTAssertTrue(app.buttons["I'll check the app myself"].waitForExistence(timeout: 5))
        sleep(1)
        picture("24 goodbye", of: app)
    }

    /// Screens wait a moment before they take a tap, and longer text scrolls.
    @MainActor private func tap(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        sleep(1)
        button.tap()
    }

    @MainActor private func type(_ name: String, in app: XCUIApplication) {
        let field = app.textFields["First name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        sleep(1)
        field.tap()
        field.typeText(name)
    }

    @MainActor private func picture(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
