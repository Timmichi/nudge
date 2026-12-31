import XCTest

/// The chat's own box (spec 010, "Opening and closing"). Run by hand with the "Nudge Journeys" scheme against `pnpm
/// dev`, like the other journeys. The chat comes from `-sample-chat`, so it needs no AI.
final class ChatBoxJourneyTests: XCTestCase {
    /// In the chat you tell Nudge what to make: Today's ＋ chips aren't there, and words left in its box wait for you.
    /// Break: the ＋ chips back over the chat's box, its words lost as it closes, a card's row over the box not tappable, or ⌄ not taking its tap.
    @MainActor
    func testTheChatHasNoMakeChipsAndKeepsItsWords() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        let answer = app.staticTexts["Here's a plan."]

        bar.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "The bar should open the chat")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The chat should open with the keyboard")
        app.typeText("Dinner Sat")
        for name in ["New promise", "New reminder", "New note"] {
            let chips = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            XCTAssertFalse(chips.contains { $0.isHittable }, "\(name) should stay on Today")
        }
        Thread.sleep(forTimeInterval: 0.6)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Chat box"
        shot.lifetime = .keepAlways
        add(shot)

        // From the card's middle: the chat goes on behind the keyboard, where a swipe wouldn't reach it.
        for _ in 1...3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.42))
                .press(
                    forDuration: 0.02,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.12)))
        }
        Thread.sleep(forTimeInterval: 1)
        let end = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        end.name = "Chat end"
        end.lifetime = .keepAlways
        add(end)
        // A row showing over the box takes its tap, in the place the ⌄ button keeps (from /code-review).
        let details = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add details'")).firstMatch
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.3))
        // Twice: the first drag also puts the keyboard away, which moves the box.
        for _ in 1...2 {
            let short = app.textFields.firstMatch.frame.minY - 44 - details.frame.midY
            from.press(
                forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: short + (short < 0 ? -10 : 10))),
                withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 0.8)
        }
        let row = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        row.name = "Chat row"
        row.lifetime = .keepAlways
        add(row)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: details.frame.midX, dy: details.frame.midY)).tap()
        XCTAssertTrue(app.staticTexts["Adding details"].waitForExistence(timeout: 3), "Add details should open")
        app.buttons["Keep it"].firstMatch.tap()
        app.scrollViews.firstMatch.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)
        let up = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        up.name = "Chat up"
        up.lifetime = .keepAlways
        add(up)

        let earlier = app.buttons["Earlier"].firstMatch
        if earlier.isHittable { earlier.tap() }
        let newest = app.buttons["Go to the newest"].firstMatch
        for _ in 0..<4 where !newest.exists { app.scrollViews.firstMatch.swipeDown(velocity: .fast) }
        XCTAssertTrue(newest.waitForExistence(timeout: 3), "⌄ should show a screen up")
        newest.tap()
        XCTAssertTrue(newest.waitForNonExistence(timeout: 5), "⌄ should take you back to the newest")

        app.buttons["Done"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5), "Done should close the chat")
        bar.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Dinner Sat", "The chat's box should keep its words")
    }
}
