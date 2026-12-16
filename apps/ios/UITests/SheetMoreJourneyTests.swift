import XCTest

/// A sheet with more below its fold (board "Exploring · one-tap promise and the promise sheet", decided 2026-12-15),
/// on NudgeUI's sample promise over the sample Today (`-today -promise`), so it needs no API. Run by hand with the
/// "Nudge Journeys" scheme, like the other journeys.
final class SheetMoreJourneyTests: XCTestCase {
    /// Break: the details showing before the swipe (the sheet opening as tall as everything), the time wheel opening
    /// under the buttons instead of scrolling into view, or a swipe up not showing the details.
    @MainActor
    func testTheDetailsShowOnceSwipedUp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-promise"]
        app.launch()
        let title = app.textFields["sheet-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "The sample promise sheet should open")
        // Until the sheet has finished rising.
        sleep(2)
        let details = app.staticTexts["Bring the good ball. Court by the library."]
        XCTAssertFalse(details.exists, "The details should wait below the fold")
        let shown = app.buttons["Already showed up"]
        let start = shown.frame
        attachScreenshot(named: "opened")

        // Turning the time: the wheel shows whole above the buttons, which are Save and Cancel now, where they were.
        app.buttons["6 PM"].tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Opening the time should swap in Save")
        sleep(1)
        attachScreenshot(named: "time-open")
        XCTAssertFalse(shown.exists, "Already showed up shouldn't be under the thumb while editing")
        XCTAssertEqual(save.frame.minY, start.minY, accuracy: 3, "Save should take Already showed up's place")
        let wheel = app.datePickers.firstMatch
        XCTAssertLessThanOrEqual(wheel.frame.maxY, save.frame.minY, "The wheel should show whole above the buttons")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(shown.waitForExistence(timeout: 5), "Cancel should bring the answers back")

        // Swiping up from the grabber shows the details and who's on it.
        let top = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(details.waitForExistence(timeout: 5), "Swiping up should show the details")
        sleep(1)
        attachScreenshot(named: "swiped-up")
        XCTAssertTrue(details.isHittable, "The details should be in view")
        XCTAssertTrue(app.buttons["Add a friend"].isHittable, "Who's on it should be in view")
    }

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
