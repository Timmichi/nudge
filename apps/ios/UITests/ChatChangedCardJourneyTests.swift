import XCTest

/// A message that changes one card of an earlier answer of several (spec 010, "One running chat"). Run by hand with
/// the "Nudge Journeys" scheme against `pnpm dev` with an AI key: it waits for Nudge's answers.
final class ChatChangedCardJourneyTests: XCTestCase {
    /// Tim on staging, 2026-12-22: "Here's the updated reminder." showed under his message with the reminder it changed
    /// four cards up, out of sight, so he never saved it. Four plans, a long talk reply so the cards scroll away, then a
    /// change to the second: the changed card shows under Nudge's new line, on screen. Break: the line alone with its
    /// card out of sight.
    @MainActor
    func testAChangedEarlierCardShowsUnderTheNewLine() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()
        send("Four plans: dinner at Lucia's, a run by the river, a call about the trip and coffee before work", in: app)
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The first send asks for the OK")
        allow.tap()
        let run = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Run by'")).firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 20), "Nudge's cards should show")

        let box = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Tell Nudge anything…"))
            .firstMatch
        box.tap()
        send("It's been a long busy week, what should I do first", in: app)
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'That sounds'")).firstMatch
                .waitForExistence(timeout: 20), "Nudge's reply should show")
        XCTAssertFalse(run.isHittable, "The run card should be out of sight, up the chat")
        attachScreenshot(named: "before-the-change")

        send("Make the run 8 AM", in: app)
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Here's the")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 20), "Nudge's line should show")
        // The card is taller than the room over the keyboard: its new time shows, and its words sit under the line.
        let time = app.staticTexts["8 AM"].firstMatch
        let shown = Date.now.addingTimeInterval(3)
        while !(time.exists && time.isHittable) && Date.now < shown { usleep(100_000) }
        XCTAssertTrue(time.isHittable, "The changed card should be on screen")
        let changed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Run by'")).firstMatch
        XCTAssertGreaterThan(changed.frame.minY, line.frame.minY, "It should be under Nudge's new line")
        attachScreenshot(named: "changed-card-under-the-line")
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
