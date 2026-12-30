import XCTest

/// The setup's story (specs/019-first-setup), tapped through from the light. Run by hand with the "Nudge Journeys"
/// scheme; it needs no server.
final class StoryJourneyTests: XCTestCase {
    /// Break: the light can't be tapped, VoiceOver finds Nudge over it, Skip only works on its letters, the flight never
    /// lands, or a reply doesn't bring Nudge's next line.
    @MainActor
    func testTheLightLeadsToTheTalkWithNudge() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-appearance", "light"]
        app.launch()

        let light = app.buttons["The light"]
        XCTAssertTrue(light.waitForExistence(timeout: 10), "The story should start with the light")
        XCTAssertFalse(
            app.buttons["Nudge"].frame.intersects(light.frame), "VoiceOver should find the light, not Nudge over it")
        light.tap()
        let skip = app.buttons["Skip"]
        skip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(
            app.staticTexts["What are you hoping for?"].waitForExistence(timeout: 10),
            "Skip should work just above its letters too")
        app.buttons["Back"].tap()
        XCTAssertTrue(light.waitForExistence(timeout: 10), "Back should start the story over")
        light.tap()
        XCTAssertTrue(app.staticTexts["Tap the light"].waitForExistence(timeout: 40), "The flight should reach Earth")
        light.tap()

        for reply in [
            "Um, hi. Do you speak English?", "What are you?", "You like bubbles?", "So why are you here?",
            "Maybe I was",
        ] {
            let button = app.buttons[reply]
            XCTAssertTrue(button.waitForExistence(timeout: 20), "You should be able to say \"\(reply)\"")
            // Long enough to hear Nudge out, and for the bubbles to come.
            sleep(6)
            if reply == "Maybe I was" {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
                sleep(2)
            }
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = reply
            picture.lifetime = .keepAlways
            add(picture)
            button.tap()
        }
    }
}
