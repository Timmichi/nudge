import XCTest

/// The setup's story (specs/019-first-setup), tapped through from the light. Run by hand with the "Nudge Journeys"
/// scheme; it needs no server.
final class StoryJourneyTests: XCTestCase {
    /// Break: the new light can't be tapped, Skip only works on its letters, Back doesn't start over, the flight never
    /// ends, or Nudge's hello doesn't lead to the friend you were thinking of.
    @MainActor
    func testTheLightLeadsToNudge() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-story", "-appearance", "light"]
        app.launch()

        let light = app.buttons["The new light"]
        XCTAssertTrue(light.waitForExistence(timeout: 10), "The story should start with the new light")
        XCTAssertTrue(app.staticTexts["Out here, every friendship is a light."].exists)
        sleep(2)
        picture("1 lights", of: app)
        let skip = app.buttons["Skip"]
        skip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        let question = app.staticTexts["Which friend is this light for?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "Skip should work just above its letters too")
        app.buttons["Back"].tap()
        XCTAssertTrue(light.waitForExistence(timeout: 10), "Back should start the story over")
        sleep(1)
        // Nudge in its UFO, then the sky: neither starts the flight.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.73)).tap()
        sleep(1)
        picture("1b nudge tapped", of: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.55)).tap()
        picture("1c sky tapped", of: app)
        XCTAssertTrue(light.exists, "Only the new light starts the flight")
        sleep(3)
        light.tap()
        sleep(1)
        picture("2 off", of: app)
        sleep(1)
        picture("3 planets", of: app)
        XCTAssertTrue(app.staticTexts["There."].waitForExistence(timeout: 10), "The flight should reach Earth")
        picture("4 earth", of: app)

        let hello = app.buttons["Hi, Nudge"]
        XCTAssertTrue(hello.waitForExistence(timeout: 30), "The flight should end with Nudge landing")
        XCTAssertTrue(app.staticTexts["The light is coming from you."].exists)
        XCTAssertTrue(light.waitForNonExistence(timeout: 5), "The opening should be gone once Nudge has landed")
        picture("5 landed", of: app)
        sleep(3)
        picture("6 out", of: app)
        hello.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        sleep(2)
        picture("7 who", of: app)
    }

    @MainActor private func picture(_ name: String, of app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
