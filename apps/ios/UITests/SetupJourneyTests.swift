import XCTest

/// The first setup (`specs/019-first-setup`), through the real app against `pnpm dev`, run by hand with the "Nudge
/// Journeys" scheme like the other journeys.
final class SetupJourneyTests: XCTestCase {
    /// A new person adds Leo, says they texted, signs in, makes a promise and lands on Today. Break: the setup closing at
    /// sign-in, something picked before it not saved, or the promise not made.
    @MainActor
    func testANewPersonEndsOnTodayWithAFriend() {
        let app = XCUIApplication()
        // SessionStore.resetSessionArgument and SetupGate.setupArgument.
        app.launchArguments = ["--reset-session", "--first-setup", "-appearance", "light"]
        app.launch()

        tap(app.buttons["Hi, Nudge"])
        tap(button(app, "Ask how week one went"))
        tap(app.buttons["Pick a friend"])
        tap(app.buttons["Type a name"])
        app.typeText("Leo")
        tap(app.buttons["Next"].firstMatch)
        tap(app.buttons["Back"])
        XCTAssertTrue(app.textFields["First name"].waitForExistence(timeout: 5), "The name field should be back")
        XCTAssertEqual(app.textFields["First name"].value as? String, "Leo", "The typed name should still be there")
        tap(app.buttons["Next"].firstMatch)
        tap(button(app, "Close friends"))
        attachScreenshot(named: "1-news")
        tap(button(app, "New job"))
        tap(button(app, "Ask about the new job"))
        tap(button(app, "Gave"))
        tap(app.buttons["Next"].firstMatch)
        attachScreenshot(named: "2-sign-in")
        tap(app.buttons["Test sign-in"])

        XCTAssertTrue(app.staticTexts["Day 1"].waitForExistence(timeout: 20), "What you did should start the flame")
        XCTAssertTrue(app.staticTexts["First friend"].exists, "Your stars should say what they're for")
        attachScreenshot(named: "3-flame")
        tap(app.buttons["Next"].firstMatch)
        attachScreenshot(named: "4-plan")
        tap(app.buttons["Pick a day"])
        XCTAssertTrue(app.buttons["Promise it"].waitForExistence(timeout: 5), "The app's own new promise should open")
        app.typeText("Dinner\n")
        app.typeText("tom\n")
        app.typeText("\n")
        attachScreenshot(named: "5-promise")
        tap(app.buttons["Promise it"])
        XCTAssertTrue(
            app.staticTexts["You have a plan with Leo"].waitForExistence(timeout: 10), "The promise should be made")
        attachScreenshot(named: "6-planned")
        tap(app.buttons["Next"].firstMatch)
        attachScreenshot(named: "7-tell")
        // Needs a phone that was never asked: erase the simulator first, as iOS remembers the answer after an uninstall.
        XCTAssertFalse(dontAllow.exists, "iOS shouldn't ask during the setup")
        tap(app.buttons["Go to Today"])

        XCTAssertTrue(app.buttons["New promise"].waitForExistence(timeout: 20), "It should end on Today")
        XCTAssertTrue(dontAllow.waitForExistence(timeout: 15), "iOS should ask once Today is there (erase first)")
        attachScreenshot(named: "8-today-asks")
        dontAllow.tap()
        app.buttons["Friends"].firstMatch.tap()
        XCTAssertTrue(button(app, "Leo").waitForExistence(timeout: 5), "Leo should be in Friends")
        attachScreenshot(named: "9-friends")
    }

    /// Someone with an account goes straight in, and can change their mind first. Break: no way back to the setup, or the
    /// setup carrying on after the sign-in.
    @MainActor
    func testSomeoneWithAnAccountSkipsIt() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "--first-setup", "-appearance", "light"]
        app.launch()

        tap(app.buttons["I already have an account"])
        tap(app.buttons["Back"])
        tap(app.buttons["I already have an account"])
        attachScreenshot(named: "1-welcome-back")
        tap(app.buttons["Test sign-in"])
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on Today")
    }

    /// iOS's question is iOS's own, not the app's.
    @MainActor
    private var dontAllow: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
    }

    /// Settings › Replay the setup goes all the way through and leaves the account as it was. Break: it asks you to sign
    /// in again, or the practice friend is saved.
    @MainActor
    func testReplayingItChangesNothing() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        tap(app.buttons["Test sign-in"])
        tap(app.buttons["Menu"].firstMatch)
        tap(app.buttons["Settings"].firstMatch)
        tap(button(app, "Replay the setup"))
        XCTAssertTrue(app.buttons["Hi, Nudge"].waitForExistence(timeout: 15), "It should start from the beginning")
        attachScreenshot(named: "1-hello")
        XCTAssertFalse(app.buttons["I already have an account"].exists, "You're signed in already")
        tap(app.buttons["Hi, Nudge"])
        tap(button(app, "Ask how week one went"))
        tap(app.buttons["Pick a friend"])
        tap(app.buttons["Type a name"])
        app.typeText("Leo")
        tap(app.buttons["Next"].firstMatch)
        tap(button(app, "Close friends"))
        attachScreenshot(named: "2-news")
        tap(button(app, "New job"))
        tap(button(app, "Ask about the new job"))
        attachScreenshot(named: "3-say-hi")
        tap(button(app, "Gave"))
        attachScreenshot(named: "3-did")
        tap(app.buttons["Next"].firstMatch)
        attachScreenshot(named: "4-flame")
        tap(app.buttons["Next"].firstMatch)
        attachScreenshot(named: "5-plan")
        tap(app.buttons["Next"].firstMatch)
        tap(app.buttons["Done"])
        attachScreenshot(named: "6-settings")
        tap(app.buttons["Back"])
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 10),
            "Today should still have no friends")
    }

    /// Setup buttons ignore a tap in their first moment, so a double tap doesn't skip a screen.
    @MainActor
    private func tap(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) should show", line: line)
        sleep(1)
        element.tap()
    }

    @MainActor
    private func button(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
