import XCTest

/// Not today on a rhythm nudge, then a look at tomorrow (specs/006-nudges: Not today sends it to tomorrow's board),
/// through the real app against `pnpm dev`, run by hand with the "Nudge Journeys" scheme like the other journeys.
/// Settings' "Fill Today with samples" makes the nudges; with three friends the second one's rhythm nudge, "Send that
/// playlist", is due in 3 days, so Not today is allowed on it, and tomorrow has nothing else on it.
final class NotTodayJourneyTests: XCTestCase {
    /// Tim, 2026-12-22: after Not today, tomorrow's pill in the strip shows the friend's photo, the nudge is on
    /// tomorrow's board, and once there nothing in the strip moves again. Break: the server leaving the nudge out of
    /// tomorrow's pill, or the strip laid out again after the board has arrived. (How the strip moves during the change
    /// isn't visible here: the frames read are the layout's, not what's drawn mid-animation. The PR's video shows it.)
    @MainActor
    func testNotTodayMovesTheNudgeToTomorrowsPill() {
        let app = XCUIApplication()
        let playlist = todayWithFourBubbles(app)
        playlist.tap()
        let notToday = app.buttons["Not today"]
        XCTAssertTrue(notToday.waitForExistence(timeout: 5), "The nudge's sheet should offer Not today")
        notToday.tap()

        // It leaves Today and lands in tomorrow's pill at once, before Today is read again.
        XCTAssertTrue(waitUntil(timeout: 3) { !playlist.exists }, "The nudge should leave Today")
        XCTAssertTrue(
            waitUntil(timeout: 3) { firstLaterDay(app).label.hasSuffix(", 1 friend") },
            "Tomorrow's pill should show Priya")

        // Switching to tomorrow: the nudge is on its board, and nothing in the strip moves after it has arrived.
        firstLaterDay(app).tap()
        XCTAssertTrue(playlist.waitForExistence(timeout: 3), "The nudge should be on tomorrow's board")
        sleep(1)
        let arrived = stripFrames(app)
        sleep(2)
        XCTAssertEqual(arrived, stripFrames(app), "Nothing in the strip should move after the board has arrived")
    }

    /// Tim, 2026-12-22: held and dropped on Not today, the bubble floats from there into tomorrow's pill. Break: it
    /// staying on Today, or tomorrow's pill without Priya's photo. (The float itself is in the PR's video.)
    @MainActor
    func testDroppingOnNotTodaySendsItToTomorrowsPill() {
        let app = XCUIApplication()
        let playlist = todayWithFourBubbles(app)
        // Held, then dragged to the set-aside pill on the left edge, level with the friend's head (`HoldAction.spot`).
        playlist.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.6, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.557)),
            withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertTrue(waitUntil(timeout: 3) { !playlist.exists }, "The nudge should leave Today")
        XCTAssertTrue(
            waitUntil(timeout: 3) { firstLaterDay(app).label.hasSuffix(", 1 friend") },
            "Tomorrow's pill should show Priya")
    }

    /// Signs in with three friends and the samples, and answers Noah's two so four bubbles are left in a cluster in
    /// view, as on a usual day, rather than scrolling; tomorrow has nobody on it. Returns Priya's rhythm nudge.
    @MainActor
    private func todayWithFourBubbles(_ app: XCUIApplication) -> XCUIElement {
        app.launchArguments = [
            "--reset-session", "-appearance", "light", "-today.heldOnce", "YES", "-today.pagedOnce", "YES",
        ]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriends(app, ["Sam", "Priya", "Noah"])
        fillTodayWithSamples(app)

        let playlist = bubble(app, for: "Priya", "Send that playlist")
        XCTAssertTrue(playlist.waitForExistence(timeout: 10), "Priya's rhythm nudge should be on Today")
        answer(app, for: "Noah", "Wish a happy birthday", with: "Skip")
        answer(app, for: "Noah", "Ask how the week went", with: "Did it")
        XCTAssertEqual(firstLaterDay(app).label.split(separator: ",").last, " 0 friends", "Tomorrow should start empty")
        return playlist
    }

    /// Opens a bubble's sheet and answers it with `button`, then waits for it to leave Today.
    @MainActor
    private func answer(_ app: XCUIApplication, for friend: String, _ words: String, with button: String) {
        let bubble = bubble(app, for: friend, words)
        XCTAssertTrue(bubble.waitForExistence(timeout: 5), "\(words) should be on Today")
        // The bubbles drift in and settle.
        sleep(1)
        bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let answer = app.buttons[button]
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "\(words) should open its sheet")
        answer.tap()
        XCTAssertTrue(waitUntil { !bubble.exists }, "\(words) should leave Today")
        sleep(2)
    }

    /// The strip's first day after today, whatever weekday that is: its label is "Wed, 1 friend".
    @MainActor
    private func firstLaterDay(_ app: XCUIApplication) -> XCUIElement {
        let days = app.buttons.matching(
            NSPredicate(format: "label MATCHES %@", "^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), [0-9]+ friends?$"))
        return days.allElementsBoundByIndex.min { $0.frame.minX < $1.frame.minX } ?? days.firstMatch
    }

    /// Today's card and the next three days in the strip, left to right.
    @MainActor
    private func stripFrames(_ app: XCUIApplication) -> [CGRect] {
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today, '")).firstMatch.frame
        let days = app.buttons.matching(
            NSPredicate(format: "label MATCHES %@", "^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), [0-9]+ friends?$")
        ).allElementsBoundByIndex.map(\.frame).sorted { $0.minX < $1.minX }
        return [today] + days.prefix(3)
    }

    @MainActor
    private func bubble(_ app: XCUIApplication, for friend: String, _ words: String) -> XCUIElement {
        // The bubble's own label starts with its friend; the pill under the strip repeats only the words.
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "\(friend), ", words)
        ).firstMatch
    }

    /// Adds friends from the empty Today, then Friends' + (Close friends each), and goes back to Today.
    @MainActor
    private func addFriends(_ app: XCUIApplication, _ names: [String]) {
        for name in names {
            let deadline = Date.now.addingTimeInterval(20)
            var add: XCUIElement?
            while add == nil && Date.now < deadline {
                add = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'")).allElementsBoundByIndex
                    .first { $0.isHittable }
                if add == nil { sleep(1) }
            }
            XCTAssertNotNil(add, "Add a friend should be on screen")
            add?.tap()
            let field = app.textFields["First name"]
            wait(
                for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)],
                timeout: 5)
            field.typeText(name)
            field.typeText("\n")
            let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
            close.tap()
            app.buttons["Add \(name)"].tap()
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
        }
        tab(app, "Today")
    }

    /// Settings' "Fill Today with samples", then back to Today.
    @MainActor
    private func fillTodayWithSamples(_ app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label == 'Menu'")).allElementsBoundByIndex.first { $0.isHittable }?
            .tap()
        app.buttons["Settings"].tap()
        let fill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fill Today with samples'")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "Settings should have Fill Today with samples")
        fill.tap()
        let done = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Go back to Today'"))
            .firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Filling should say it's done")
        app.buttons["Back"].tap()
        tab(app, "Today")
    }

    /// The tab bar's tab (the day strip has a "Today" too).
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        var tab: XCUIElement?
        let deadline = Date.now.addingTimeInterval(10)
        while tab == nil && Date.now < deadline {
            tab = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
                .filter(\.isHittable).max { $0.frame.minY < $1.frame.minY }
            if tab == nil { sleep(1) }
        }
        tab?.tap()
        sleep(1)
    }

    private func waitUntil(timeout: TimeInterval = 5, _ done: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !done() && Date.now < deadline { usleep(200_000) }
        return done()
    }
}
