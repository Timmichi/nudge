import XCTest

/// A message that changes one card of an earlier answer of several (spec 010, "One running chat"). Run by hand with
/// the "Nudge Journeys" scheme against `pnpm dev` with an AI key: it waits for Nudge's answers.
final class ChatChangedCardJourneyTests: XCTestCase {
    /// Tim on staging, 2026-12-22: "Here's the updated reminder." showed under his message with the reminder it changed
    /// four cards up, out of sight, so he never saved it. Four things, a long talk reply so the cards scroll away, then
    /// a message that changes the reminder: it shows under Nudge's new line, on screen. Break: the line alone with its
    /// card out of sight.
    @MainActor
    func testAChangedReminderShowsUnderTheNewLine() {
        change(
            "Four things: dinner at Lucia's, a run by the river, pick up prescriptions and coffee before work",
            card: "Pick up prescriptions", with: "Create a reminder to pick up prescriptions tomorrow after work",
            shows: "5:30 PM", named: "reminder")
    }

    /// The same for a plan.
    @MainActor
    func testAChangedPlanShowsUnderTheNewLine() {
        change(
            "Four plans: dinner at Lucia's, a run by the river, a call about the trip and coffee before work",
            card: "Run by", with: "Make the run 8 AM", shows: "8 AM", named: "plan")
    }

    @MainActor
    private func change(_ first: String, card: String, with words: String, shows part: String, named name: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()
        send(first, in: app)
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The first send asks for the OK")
        allow.tap()
        let shown = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", card)).firstMatch
        XCTAssertTrue(shown.waitForExistence(timeout: 20), "Nudge's cards should show")

        app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Tell Nudge anything…")).firstMatch.tap()
        send("It's been a long busy week, what should I do first", in: app)
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'That sounds'")).firstMatch
                .waitForExistence(timeout: 20), "Nudge's reply should show")
        XCTAssertFalse(shown.isHittable, "The card should be out of sight, up the chat")
        attachScreenshot(named: "\(name)-before")

        send(words, in: app)
        // Four cards come under "Here are…"; the change's own line is "Here's the…".
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Here's the")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 20), "Nudge's line should show")
        // With the keyboard down, your words, Nudge's line and the whole card fit.
        hideKeyboard(in: app)
        // The card's own row, the newest thing with the new time (Nudge's line says it too).
        let rows = app.descendants(matching: .any).matching(
            NSPredicate(format: "label ENDSWITH %@ AND NOT label BEGINSWITH 'Here'", part))
        let changed = rows.element(boundBy: max(0, rows.count - 1))
        let end = Date.now.addingTimeInterval(3)
        while !(changed.exists && changed.isHittable) && Date.now < end { usleep(100_000) }
        attachScreenshot(named: "\(name)-after")
        XCTAssertTrue(changed.exists && changed.isHittable, "The changed card should be on screen")
        XCTAssertGreaterThan(changed.frame.minY, line.frame.minY, "It should be under Nudge's new line")
    }

    /// Drags the keyboard away, then back to the newest.
    @MainActor
    private func hideKeyboard(in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        // From the chat's own edge, above the pills and the box.
        let top = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: 8, dy: keyboard.frame.minY - 220))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 520)))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5), "The keyboard should go")
        app.swipeUp()
    }

    /// Types `words` and sends them once the keyboard is back (typing from the test hides it for a moment).
    @MainActor
    private func send(_ words: String, in app: XCUIApplication) {
        app.typeText(words)
        let keyboard = app.keyboards.firstMatch
        let back = Date.now.addingTimeInterval(5)
        while !(keyboard.exists && keyboard.isHittable) && Date.now < back { usleep(100_000) }
        let send = app.buttons["Send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 3), "Send should show")
        send.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(
                timeout: 5) || app.buttons["Allow"].exists, "The words should send")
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
