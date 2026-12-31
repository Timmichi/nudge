import XCTest

/// The setup's story (specs/019-first-setup), tapped through from the light. Run by hand with the "Nudge Journeys"
/// scheme; it needs no server.
final class StoryJourneyTests: XCTestCase {
    /// Break: the light can't be tapped, Skip only works on its letters, Back doesn't start over, the way down never
    /// ends, or Nudge's hello doesn't lead to the first question.
    @MainActor
    func testTheLightLeadsToNudge() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-appearance", "light"]
        app.launch()

        let light = app.buttons["The light"]
        XCTAssertTrue(light.waitForExistence(timeout: 10), "The story should start with the light")
        picture("1 light", of: app)
        let skip = app.buttons["Skip"]
        skip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        let question = app.staticTexts["What are you hoping for?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "Skip should work just above its letters too")
        app.buttons["Back"].tap()
        XCTAssertTrue(light.waitForExistence(timeout: 10), "Back should start the story over")
        sleep(1)
        light.tap()

        let hello = app.buttons["Hi, Nudge"]
        XCTAssertTrue(hello.waitForExistence(timeout: 30), "The light should lead down to Nudge")
        XCTAssertTrue(app.staticTexts["I'm Nudge. I followed the light to you."].exists)
        XCTAssertTrue(light.waitForNonExistence(timeout: 5), "The opening should be gone once Nudge has said hello")
        sleep(2)
        picture("2 hello", of: app)
        hello.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 10))
    }

    @MainActor private func picture(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
