import XCTest

/// A sheet with more below its fold (board "Exploring · one-tap promise and the promise sheet", decided 2026-12-15),
/// on NudgeUI's sample promise over the sample Today (`-today -promise`), so it needs no API. Run by hand with the
/// "Nudge Journeys" scheme, like the other journeys.
final class SheetMoreJourneyTests: XCTestCase {
    /// Break: the details showing before the swipe (the sheet opening as tall as everything), the time wheel opening
    /// under the buttons or on another time than the promise's, a row scrolled under the grabber to make room for it,
    /// Save and Cancel coming back while it's open (edit in place, 2026-12-16), the sheet staying as tall as the wheel
    /// made it once the wheel closes, or a swipe up not showing the details.
    @MainActor
    func testTheDetailsShowOnceSwipedUp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-promise"]
        app.launch()
        let title = app.descendants(matching: .any)["title-words"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "The sample promise sheet should open")
        // Until the sheet has finished rising.
        sleep(2)
        let details = app.staticTexts["Bring the good ball. Court by the library."]
        XCTAssertFalse(details.exists, "The details should wait below the fold")
        let shown = app.buttons["Already showed up"]
        let start = shown.frame
        let titleTop = title.frame.minY
        attachScreenshot(named: "opened")

        // Turning the time: the wheel shows whole above the buttons, which stay where they were, with no Save.
        app.buttons["6 PM"].tap()
        let wheel = app.datePickers.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "Tapping the time should open the wheel")
        sleep(1)
        attachScreenshot(named: "time-open")
        XCTAssertFalse(app.buttons["Save"].exists, "Edit in place has no Save")
        XCTAssertEqual(shown.frame.minY, start.minY, accuracy: 3, "Already showed up should stay where it was")
        XCTAssertLessThanOrEqual(wheel.frame.maxY, shown.frame.minY, "The wheel should show whole above the buttons")
        // Frame G: the wheel on the promise's 6 PM, and the card from its top row, clear of the grabber.
        let wheels = app.pickerWheels.allElementsBoundByIndex.compactMap { $0.value as? String }
        XCTAssertEqual(wheels.count, 3)
        XCTAssertTrue(wheels.first?.hasPrefix("6") == true, "The wheel should open on 6 PM, not \(wheels)")
        XCTAssertTrue(wheels.dropFirst().first?.hasPrefix("00") == true, "The wheel should open on 6:00, not \(wheels)")
        XCTAssertEqual(wheels.last, "PM")
        // Scrolled, the fields show only below the clear strip that holds the grabber, and the day's row whole.
        let fields = app.scrollViews.containing(.datePicker, identifier: nil).firstMatch
        let day = app.otherElements.matching(NSPredicate(format: "value == 'Locked on its day'")).firstMatch
        XCTAssertGreaterThanOrEqual(
            day.frame.minY, fields.frame.minY, "The day's row shouldn't scroll under the grabber")
        app.buttons["6 PM"].tap()
        XCTAssertTrue(waitUntil { !wheel.exists }, "Done on the time's row should close the wheel")
        sleep(1)
        attachScreenshot(named: "time-closed")
        XCTAssertEqual(title.frame.minY, titleTop, accuracy: 3, "The sheet should shrink back to where it opened")

        // Swiping up from the grabber shows the details and who's on it.
        let top = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(details.waitForExistence(timeout: 5), "Swiping up should show the details")
        sleep(1)
        attachScreenshot(named: "swiped-up")
        XCTAssertTrue(details.isHittable, "The details should be in view")
        XCTAssertTrue(app.buttons["Add a friend"].isHittable, "Who's on it should be in view")
    }

    private func waitUntil(timeout: TimeInterval = 5, _ done: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !done() && Date.now < deadline { usleep(200_000) }
        return done()
    }

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
