import XCTest

/// Moving between days on Today's sample (spec F3, Q25), without the API.
final class TodayDaysJourneyTests: XCTestCase {
    /// Tim, 2026-12-13: on a day with nothing on it, only the board changes; the date line, the title, the chips and the
    /// day strip stay exactly where they are on a full day. Break: an empty day's pill or header laid out differently
    /// (its name centred in the pill, a shorter title row) moves a frame here.
    @MainActor
    func testAnEmptyDayMovesNothingOnTop() {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-today.heldOnce", "YES", "-today.pagedOnce", "YES"]
        app.launch()
        // Sat is the sample's empty day, off the screen's edge until another day is picked (today's card contracts to a
        // pill). Picking it scrolls the strip to show it; Fri, picked next, is already in view, so the strip stays put
        // and the two compare like for like.
        pick("Thu", in: app)
        pick("Sat", in: app)
        // An empty day is a blank board (the motion prototype's): no bubble, no words.
        XCTAssertFalse(fridaysBubble(in: app).exists)
        let empty = topFrames(app, day: "Sat", date: "Nov 28")
        pick("Fri", in: app)
        XCTAssertTrue(fridaysBubble(in: app).waitForExistence(timeout: 2))
        let full = topFrames(app, day: "Fri", date: "Nov 27")
        XCTAssertEqual(empty.count, 10)
        XCTAssertEqual(empty, full)
    }

    /// The pill row steps aside while a bubble is held (spec F6) and comes back once it's home, so a bubble let go over
    /// its space never springs back under it. Break: the row back at once, over the returning bubble, or never back.
    @MainActor
    func testTheRowStepsAsideForAHoldAndComesBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-today.heldOnce", "YES", "-today.pagedOnce", "YES"]
        app.launch()
        let row = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        // Hold Basketball and let it go low, over the row's space.
        let bubble = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.44))
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.84))
        bubble.press(forDuration: 0.6, thenDragTo: low, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertFalse(row.exists, "The row should wait for the bubble to get home")
        XCTAssertTrue(app.buttons["Coming up"].isHittable, "The tabs should stay all along")
        XCTAssertTrue(row.waitForExistence(timeout: 3), "The row should come back once the bubble is home")
    }

    @MainActor
    private func pick(_ day: String, in app: XCUIApplication) {
        let pill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(day), ")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        // The board slides and the strip springs: let them settle.
        sleep(2)
    }

    @MainActor
    private func any(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The header's date line, title and three chips, and the strip's five days, top to bottom and left to right.
    @MainActor
    private func topFrames(_ app: XCUIApplication, day: String, date: String) -> [CGRect] {
        let dateLine = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", date)).firstMatch
        let header = [
            dateLine, app.buttons[day], any(app, "41 day streak"), any(app, "45 stars"), any(app, "Menu"),
        ]
        let strip = ["Today", "Wed", "Thu", "Fri", "Sat"].map {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\($0), ")).firstMatch
        }
        return (header + strip).enumerated().map { index, element in
            XCTAssertTrue(element.exists, "\(element)")
            // The date line and the title are only as wide as their words ("Sat" and "Fri"): where they start and how
            // tall they are must match.
            var frame = element.frame
            if index < 2 { frame.size.width = 0 }
            return frame
        }
    }

    /// Fri's "Call Leo", however the bubble groups its words for VoiceOver.
    private func fridaysBubble(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Call Leo")).firstMatch
    }
}
