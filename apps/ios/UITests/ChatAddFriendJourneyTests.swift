import XCTest

/// Adding a friend from "Who is Lily?" (spec 010). Run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like
/// the other journeys. The card comes from `-sample-who`: the local API has no AI key.
final class ChatAddFriendJourneyTests: XCTestCase {
    /// "Add Lily" opens the Add a friend sheet with Lily's name in it, over the chat; once added, Lily is on the dinner
    /// and it can be promised. Break: the sheet opening empty or under the chat, the chat closing, or the card still
    /// asking who Lily is.
    @MainActor
    func testAddLilyFromTheChatThenPromiseIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat", "-sample-who"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()

        let add = app.buttons["Add Lily"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "The chat should offer to add Lily")
        XCTAssertFalse(app.buttons["Promise it"].firstMatch.isEnabled, "Promise it should wait for Lily")
        attachScreenshot(named: "1-who-is-lily")

        add.tap()
        XCTAssertTrue(app.staticTexts["Shows as Lily in Nudge. Add the rest any time."].waitForExistence(timeout: 5))
        attachScreenshot(named: "2-name-filled-in")
        app.buttons["Next"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friend'")).firstMatch.tap()
        attachScreenshot(named: "3-how-close")
        app.buttons["Add Lily"].firstMatch.tap()

        // The first friend with a rhythm: iOS asks about notifications.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let promise = app.buttons["Promise it"].firstMatch
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: promise)
        wait(for: [ready], timeout: 10)
        XCTAssertFalse(app.buttons["Add Lily"].exists, "Nothing is left to add")
        Thread.sleep(forTimeInterval: 1)
        attachScreenshot(named: "4-lily-is-on-it")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        promise.tap()
        let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Promised · Dinner with Lily'"))
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 10), "The dinner should be promised")
        attachScreenshot(named: "5-promised")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
