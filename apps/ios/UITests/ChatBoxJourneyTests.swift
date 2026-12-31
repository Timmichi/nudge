import XCTest

/// The chat's own box (spec 010, "Opening and closing"). Run by hand with the "Nudge Journeys" scheme against `pnpm
/// dev`, like the other journeys. The chat comes from `-sample-chat`, so it needs no AI.
final class ChatBoxJourneyTests: XCTestCase {
    /// In the chat you tell Nudge what to make: Today's ＋ chips aren't there, and words left in its box wait for you.
    /// Break: the ＋ chips back over the chat's box, or its words lost as it closes.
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

        app.scrollViews.firstMatch.swipeUp(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)
        let end = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        end.name = "Chat end"
        end.lifetime = .keepAlways
        add(end)
        app.scrollViews.firstMatch.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)
        let up = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        up.name = "Chat up"
        up.lifetime = .keepAlways
        add(up)

        app.buttons["Done"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5), "Done should close the chat")
        bar.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Dinner Sat", "The chat's box should keep its words")
    }
}
