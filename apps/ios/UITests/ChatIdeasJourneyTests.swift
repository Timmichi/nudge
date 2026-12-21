import XCTest

/// Ideas in the chat as a conversation (spec 010, item 7). Run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like the other journeys. The ideas come from `-sample-ideas`: the local API has no AI key.
final class ChatIdeasJourneyTests: XCTestCase {
    /// Tap an idea: its words go in the chat, "Here's a plan." asks "Which day works?" over a promise card for Noah that
    /// counts as a meet up, and the link opens the day tray. The ideas don't move or resize. Break: a tap making no
    /// card, the card missing its friend or kind, the link not opening the tray, or the ideas changing size.
    @MainActor
    func testTapAnIdeaThenPickItsDay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat", "-sample-ideas"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()

        let tacos = app.buttons["Get tacos with Noah"].firstMatch
        XCTAssertTrue(tacos.waitForExistence(timeout: 5), "The chat should open on the sample ideas")
        let last = app.buttons["Send Noah the road trip playlist"].firstMatch
        let height = last.frame.maxY - tacos.frame.minY
        attachScreenshot(named: "1-ideas")

        tacos.tap()
        let whichDay = app.buttons["Which day works?"].firstMatch
        XCTAssertTrue(whichDay.waitForExistence(timeout: 3), "Nudge should ask which day works")
        XCTAssertTrue(app.staticTexts["Here's a plan."].exists, "The plan line should come first")
        let meetUp = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Counts as Meet up'"))
        XCTAssertTrue(meetUp.firstMatch.exists, "The card should count as a meet up")
        attachScreenshot(named: "2-card")

        // Back up to the ideas, which stayed where they were.
        let chat = app.scrollViews.firstMatch
        for _ in 0..<3 where !(tacos.exists && tacos.isHittable) { chat.swipeDown() }
        XCTAssertEqual(tacos.value as? String, "Picked", "The tapped idea should be ticked")
        XCTAssertEqual(last.frame.maxY - tacos.frame.minY, height, accuracy: 1, "The ideas shouldn't change size")
        for _ in 0..<3 where !(whichDay.exists && whichDay.isHittable) { chat.swipeUp() }

        whichDay.tap()
        XCTAssertTrue(app.staticTexts["Changing the day"].waitForExistence(timeout: 3), "The day tray should open")
        attachScreenshot(named: "3-day-tray")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
