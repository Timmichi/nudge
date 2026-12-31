import XCTest

/// The first setup (`specs/019-first-setup`), through the real app against `pnpm dev`, run by hand with the "Nudge
/// Journeys" scheme like the other journeys.
final class SetupJourneyTests: XCTestCase {
    /// A new person texts Leo, signs in and lands on Today. Break: the setup closing at sign-in, something said before it
    /// not saved, or iOS asking about notifications before "Tell me".
    @MainActor
    func testANewPersonEndsOnTodayWithAFriend() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // SessionStore.resetSessionArgument and SetupGate.setupArgument.
        app.launchArguments = ["--reset-session", "--first-setup", "-appearance", "light"]
        app.launch()

        tap(app.buttons["Skip"])
        tap(app.buttons["Get back in touch with someone"])
        tap(app.buttons["Next"])
        tap(app.buttons["Let's start with one friend"])
        tap(app.buttons["Is there someone you miss?"])
        type("Priya", in: app)
        tap(app.buttons["Save for later"])
        tap(app.buttons["Type a name"])
        type("Leo", in: app)
        tap(app.buttons["Next"])
        tap(app.buttons["Leo has something coming up"])
        let what = app.textFields["What is it?"]
        tap(what)
        what.typeText("the wedding\n")
        tap(app.buttons["Tomorrow"])

        // From 10 PM to 8 AM the first button is the reminder.
        let send = app.buttons["Text Leo"]
        tap(send.waitForExistence(timeout: 5) ? send : app.buttons["Text now"])
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        XCTAssertTrue(messages.wait(for: .runningForeground, timeout: 10))
        app.activate()
        tap(app.buttons["Yes, I did"])
        for _ in 1...3 { tap(app.buttons["Tap to go on"]) }
        tap(button(app, "Get closer"))
        tap(app.buttons["Next"])
        attachScreenshot(named: "1-sign-in")
        tap(app.buttons["Test sign-in"])

        let tellMe = button(app, "Tell me on")
        XCTAssertTrue(tellMe.waitForExistence(timeout: 20), "Everything should be saved")
        attachScreenshot(named: "2-goodbye")
        // Needs a phone that was never asked: erase the simulator first, as iOS remembers the answer after an uninstall.
        XCTAssertFalse(dontAllow.exists, "iOS shouldn't ask during the setup")
        tap(tellMe)

        XCTAssertTrue(app.buttons["New promise"].waitForExistence(timeout: 20), "It should end on Today")
        XCTAssertTrue(dontAllow.waitForExistence(timeout: 15), "iOS should ask once Today is there (erase first)")
        attachScreenshot(named: "3-today-asks")
        dontAllow.tap()
        attachScreenshot(named: "4-today-offers-the-tour")
        tap(app.buttons["Show me"])
        takeTheTour(app)
        XCTAssertTrue(app.buttons["New promise"].waitForExistence(timeout: 10), "It should be back on your own Today")
        XCTAssertFalse(app.buttons["Show me"].exists, "It should only offer once")
        attachScreenshot(named: "4-today")
        tap(app.buttons["Coming up"].firstMatch)
        XCTAssertTrue(
            element(app, "Ask Leo how it went").waitForExistence(timeout: 10), "The day Nudge is back should be there")
        XCTAssertTrue(element(app, "What's after today").waitForExistence(timeout: 5), "Coming up should have its tip")
        attachScreenshot(named: "5-coming-up-tip")
        tap(app.buttons["Got it"])
        attachScreenshot(named: "5-coming-up")
        tap(app.buttons["Friends"].firstMatch)
        XCTAssertTrue(element(app, "to see more").waitForExistence(timeout: 5), "Friends should have its tip")
        attachScreenshot(named: "6-friends-tip")
        tap(app.buttons["Got it"])
        XCTAssertTrue(button(app, "Leo").waitForExistence(timeout: 5), "Leo should be in Friends")
        XCTAssertTrue(button(app, "Priya").exists, "The one you miss should be too")
        attachScreenshot(named: "6-friends")
        tap(app.buttons["Notes"].firstMatch)
        XCTAssertTrue(element(app, "wedding on").waitForExistence(timeout: 10), "The wedding should be a note")
        XCTAssertTrue(element(app, "Keep what you learn").waitForExistence(timeout: 5), "Notes should have its tip")
        attachScreenshot(named: "7-notes-tip")
        tap(app.buttons["Got it"])
        attachScreenshot(named: "7-notes")
        tap(app.buttons["Friends"].firstMatch)
        XCTAssertFalse(element(app, "to see more").waitForExistence(timeout: 2), "A tip should show once")
    }

    /// Someone with an account goes straight in, and can change their mind first. Break: no way back to the setup, or the
    /// setup carrying on after the sign-in.
    @MainActor
    func testSomeoneWithAnAccountSkipsIt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "--first-setup", "-appearance", "light"]
        app.launch()

        attachScreenshot(named: "1-light")
        tap(app.buttons["I already have an account"])
        tap(app.buttons["Back"])
        tap(app.buttons["I already have an account"])
        attachScreenshot(named: "2-welcome-back")
        tap(app.buttons["Test sign-in"])
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on Today")
    }

    /// Settings › Replay the setup goes all the way through and leaves the account as it was. Break: it asks you to sign
    /// in again, or the practice friend is saved.
    @MainActor
    func testReplayingItChangesNothing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        tap(app.buttons["Test sign-in"])
        tap(app.buttons["Menu"].firstMatch)
        tap(app.buttons["Settings"].firstMatch)
        tap(button(app, "Replay the setup"))
        XCTAssertTrue(app.buttons["The light"].waitForExistence(timeout: 15), "It should start from the beginning")
        attachScreenshot(named: "1-light")
        XCTAssertFalse(app.buttons["I already have an account"].exists, "You're signed in already")
        tap(app.buttons["Skip"])
        attachScreenshot(named: "2-hopes")
        XCTAssertFalse(app.buttons["I already have an account"].exists, "You're signed in already")
        tap(app.buttons["Skip"])
        tap(app.buttons["Type a name"])
        type("Leo", in: app)
        tap(app.buttons["Next"])
        tap(app.buttons["Not now"])
        tap(app.buttons["No thanks"])
        attachScreenshot(named: "3-care")
        tap(app.buttons["Next"])
        XCTAssertTrue(
            app.buttons["I'll check the app myself"].waitForExistence(timeout: 5), "It shouldn't ask to sign in")
        attachScreenshot(named: "4-goodbye")
        tap(app.buttons["I'll check the app myself"])
        attachScreenshot(named: "5-settings")
        tap(app.buttons["Back"])
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 10),
            "Today should still have no friends")
    }

    /// The tour from Settings, all the way through, then stopped with the reminders open. Break: a step that can't be
    /// finished, or no way out.
    @MainActor
    func testShowMeAroundFromSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        tap(app.buttons["Test sign-in"])
        tap(app.buttons["Menu"].firstMatch)
        tap(app.buttons["Settings"].firstMatch)
        tap(button(app, "Show me around"))
        takeTheTour(app)
        tap(button(app, "Show me around"))
        tap(button(app, "Reminders"))
        XCTAssertTrue(element(app, "Buy a birthday card").waitForExistence(timeout: 5))
        tap(app.buttons["Stop"])
        XCTAssertTrue(button(app, "Show me around").waitForExistence(timeout: 5), "Stop should go back to Settings")
    }

    @MainActor
    private func takeTheTour(_ app: XCUIApplication) {
        let bubble = element(app, "Say hi to a friend")
        tap(bubble)
        XCTAssertTrue(element(app, "Almost.").waitForExistence(timeout: 5), "A tap should say to hold it")
        attachScreenshot(named: "tour-1-almost")
        // "Did it" is lower on the smallest iPhone at the largest text, where the strip is taller.
        let didIt = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: app.frame.height < 700 ? 0.64 : 0.46))
        bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.8, thenDragTo: didIt,
            withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(element(app, "Now swipe sideways").waitForExistence(timeout: 10), "Any action should count")
        attachScreenshot(named: "tour-2-days")
        // Between the strip and Nudge's words, also on the smallest iPhone at the largest text.
        let board = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.55))
        board.press(forDuration: 0.05, thenDragTo: left)
        XCTAssertTrue(element(app, "That's tomorrow.").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-3-tomorrow")
        left.press(forDuration: 0.05, thenDragTo: board)
        XCTAssertTrue(element(app, "wait in your reminders").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-4-reminders")
        tap(button(app, "Reminders"))
        XCTAssertTrue(element(app, "Buy a birthday card").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-5-tray")
        XCTAssertTrue(
            element(app, "wait in your reminders").waitForNonExistence(timeout: 2),
            "Those words shouldn't cover the tray")
        tap(app.buttons["Buy a birthday card"])
        XCTAssertTrue(element(app, "That works on your own reminders.").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-5b-tapped")
        tap(button(app, "Reminders"))
        XCTAssertTrue(element(app, "Stuck? Ask me here.").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-6-ask")
        // The last one: from Today's offer, the real Today's mic is still there under the tour.
        let mics = app.buttons.matching(identifier: "Talk to Nudge")
        tap(mics.element(boundBy: mics.count - 1))
        XCTAssertTrue(element(app, "How do I move a reminder?").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-7-answer")
        tap(app.buttons["Got it"])
        XCTAssertTrue(element(app, "That's all you need.").waitForExistence(timeout: 5))
        attachScreenshot(named: "tour-8-end")
        tap(app.buttons["Done"])
    }

    /// iOS's question is iOS's own, not the app's.
    @MainActor
    private var dontAllow: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
    }

    /// The story's screens ignore a tap in their first moment, so a double tap doesn't skip one.
    @MainActor
    private func tap(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) should show", line: line)
        sleep(1)
        element.tap()
    }

    @MainActor
    private func type(_ name: String, in app: XCUIApplication) {
        tap(app.textFields["First name"])
        app.typeText(name)
    }

    @MainActor
    private func button(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
        ).firstMatch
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
