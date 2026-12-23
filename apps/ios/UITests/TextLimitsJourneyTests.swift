import XCTest

/// Fields that stop at the server's limit and grow as they wrap (text-field sweep, 2026-12-22), through the real app,
/// run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like FriendsJourneyTests.
final class TextLimitsJourneyTests: XCTestCase {
    /// Break: a first name past 60 characters typed in full, which greys out Next with nothing saying why.
    @MainActor
    func testANameStopsAtSixtyWithACounter() throws {
        let app = signIn()
        try tapAddAFriend(app)
        let name = app.textFields["First name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Add a friend should open the add sheet")
        name.typeText("Maximiliana Alexandrina Josephine Bartholomew Featherstonehaugh Jones")
        attachScreenshot(named: "long-name")
        XCTAssertEqual((name.value as? String)?.count, 60, "The first name should stop at 60 characters")
        XCTAssertTrue(app.staticTexts["0 characters left"].exists, "The counter should say none are left")
        XCTAssertTrue(app.buttons["Next"].isEnabled, "Next should still work with a 60-character name")
    }

    /// Break: "Anything to remember" staying one line, so only a sliver of a long note shows.
    @MainActor
    func testWeCaughtUpsNoteGrowsAsItWraps() throws {
        let app = signIn()
        try tapAddAFriend(app)
        app.textFields["First name"].typeText("Jeun\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jeun"].tap()
        XCTAssertTrue(app.buttons["Jeun"].waitForExistence(timeout: 10), "Jeun should be in the list")
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["We caught up"].tap()
        let note = app.textFields["caught-up-remember"]
        XCTAssertTrue(note.waitForExistence(timeout: 5), "We caught up should open its sheet")
        sleep(1)
        let oneLine = note.frame.height
        note.tap()
        note.typeText("Bring the folding chairs and the big blue cooler to the park, then text Priya the address.")
        sleep(1)
        attachScreenshot(named: "note-wrapped")
        XCTAssertGreaterThan(note.frame.height, oneLine * 1.8, "The note should grow as it wraps")
        // Up to 4 lines, then it scrolls inside.
        note.typeText(" Ask Noah about the game on Saturday and whether his sister still needs a ride to the airport.")
        note.typeText(" Remember the birthday card for Sam and the photos from the lake for Jeun's mom.")
        sleep(1)
        attachScreenshot(named: "note-four-lines")
        XCTAssertLessThan(note.frame.height, oneLine * 4.5, "The note should stop growing at 4 lines")
    }

    @MainActor
    private func signIn() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        return app
    }

    /// The empty Today's Add a friend: the one on screen (another can sit off it, behind the frame).
    @MainActor
    private func tapAddAFriend(_ app: XCUIApplication) throws {
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        try XCTUnwrap(onScreen, "Should land on Today, with Add a friend").tap()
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
