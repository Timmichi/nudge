import XCTest

/// The story's screens after the talk (specs/019-first-setup): hopes, Nudge's help and one friend. Run by hand with the
/// "Nudge Journeys" scheme; it needs no server.
final class StoryFriendJourneyTests: XCTestCase {
    /// Break: an answer can't be picked, Next stays off, or a typed name doesn't go on.
    @MainActor
    func testHopesLeadToAFriend() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-hopes"]
        app.launch()

        let next = app.buttons["Next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertFalse(next.isEnabled, "Nothing is picked yet")
        picture("1 hopes", of: app)
        tap(app.buttons["Get back in touch with someone"])
        tap(app.buttons["Feel less nervous about reaching out"])
        picture("2 hopes picked", of: app)
        tap(next)
        XCTAssertTrue(app.buttons["Let's start with one friend"].waitForExistence(timeout: 5))
        sleep(7)
        picture("3 help", of: app)
        tap(app.buttons["Let's start with one friend"])
        XCTAssertTrue(app.staticTexts["Who should we start with?"].waitForExistence(timeout: 5))
        sleep(1)
        picture("4 friend", of: app)

        tap(app.buttons["Is there someone you miss?"])
        type("Priya", in: app)
        picture("5 missed", of: app)
        tap(app.buttons["Save for later"])
        XCTAssertTrue(
            app.staticTexts["I'll bring up Priya soon. Who's easy to text today?"].waitForExistence(timeout: 5))
        sleep(1)
        picture("6 friend, one missed", of: app)

        tap(app.buttons["Type a name"])
        type("Christopher-Alexander Montgomery-Fitzgerald the Third Junio", in: app)
        picture("7 long name", of: app)
        tap(next)
        sleep(2)
        picture("8 after", of: app)
    }

    /// Break: the text never reaches Messages, coming back doesn't ask about it, the light moment gets stuck, or a
    /// long line in the box scrolls sideways.
    @MainActor
    func testATextToLeoLightsThemUp() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-hopes"]
        app.launch()
        tap(app.buttons["Skip"])
        tap(app.buttons["Type a name"])
        type("Leo", in: app)
        tap(app.buttons["Next"])

        XCTAssertTrue(app.staticTexts["What could you text Leo?"].waitForExistence(timeout: 5))
        sleep(1)
        picture("10 question", of: app)
        tap(app.buttons["Another question"])
        XCTAssertTrue(app.staticTexts["What did you and Leo last laugh about?"].waitForExistence(timeout: 5))
        picture("11 another question", of: app)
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
        XCTAssertTrue(app.staticTexts["Did you text Leo?"].waitForExistence(timeout: 10))
        sleep(1)
        picture("17 did you", of: app)
        tap(app.buttons["Yes, I did"])
        for part in ["18 found", "19 shared", "20 back"] {
            let on = app.buttons["Tap to go on"]
            XCTAssertTrue(on.waitForExistence(timeout: 5))
            sleep(1)
            picture(part, of: app)
            on.tap()
        }

        XCTAssertTrue(app.staticTexts["What would you like with Leo?"].waitForExistence(timeout: 5))
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Get closer'")).firstMatch)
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
