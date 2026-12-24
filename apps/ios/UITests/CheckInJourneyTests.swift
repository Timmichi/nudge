import XCTest

/// The check-in through the real app and server (F7 task 8), run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like the other journeys. Settings' staging rows make the days: samples on Today, then Next day.
final class CheckInJourneyTests: XCTestCase {
    // Break: the sheet not opening by itself once a day waits, a tap not saving at once (the row's line and the
    // footer saying so), a No on a promise not asking "Still want to…?", Finish later leaving no way back (the pill
    // under the strip), the reopened sheet losing the answers given, Back to Today missing once every row has an
    // answer, the cleared words missing on a day that clears, the day not settling after a quick Back to Today, or days away shown as if it were only yesterday (specs/008-stars-streak, "Each tap counts").
    @MainActor
    func testTheCheckInAsksAboutYesterday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriends(app, ["Priya", "Noah", "Leo"])
        backToToday(app)
        staging(app, "Fill Today with samples", until: "Go back to Today")
        staging(app, "Next day", until: "It's now")

        XCTAssertTrue(
            app.staticTexts["Did these happen yesterday?"].waitForExistence(timeout: 20),
            "The check-in should open by itself once yesterday waits")
        XCTAssertTrue(app.buttons["Finish later"].exists, "Nothing answered yet: the footer is Finish later")
        attachScreenshot(named: "1-open")

        app.buttons["No"].firstMatch.tap()
        // "Still want to go for a run…?", or "Still want basketball…?" when the title isn't a verb (docs/copy.md): which
        // promise comes first isn't fixed.
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Still want '")).firstMatch
                .waitForExistence(timeout: 5),
            "A No on a promise should ask what happens to it")
        XCTAssertTrue(app.staticTexts["Broken"].waitForExistence(timeout: 10), "The No should save at once")
        let skips = app.buttons.matching(NSPredicate(format: "label == 'Skip'")).allElementsBoundByIndex
        XCTAssertTrue(skips.contains { $0.isSelected }, "Skip should be lit: the plain No")
        XCTAssertTrue(app.buttons["Saved · Finish later"].exists, "Something saved: the footer says so")
        attachScreenshot(named: "2-after-a-no")

        app.buttons["Saved · Finish later"].tap()
        let pill = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'settle'")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "Finish later should leave the pill under the strip")
        attachScreenshot(named: "3-after-closing")
        pill.tap()
        XCTAssertTrue(
            app.staticTexts["Did these happen yesterday?"].waitForExistence(timeout: 5), "The pill should open it again"
        )
        XCTAssertTrue(app.staticTexts["Broken"].exists, "Opened again, it should show the answer given")
        attachScreenshot(named: "4-reopened")

        answerEveryRowYes(app)
        XCTAssertTrue(app.buttons["Back to Today"].waitForExistence(timeout: 10), "Every row answered: Back to Today")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kept'")).firstMatch.exists,
            "A Yes should say what happened in its row")
        // Every row a Yes: the server says the day shows up, so the sheet says it's cleared (specs/008-stars-streak,
        // "Finishing the check-in").
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'is cleared. Your streak goes up'")).firstMatch
                .waitForExistence(timeout: 5),
            "A day that clears should say so in the sheet's note")
        attachScreenshot(named: "5-ready")
        app.buttons["Back to Today"].tap()
        XCTAssertTrue(
            app.staticTexts["Did these happen yesterday?"].waitForNonExistence(timeout: 10),
            "Back to Today should close the check-in")
        XCTAssertFalse(pill.exists, "Nothing left to settle, so no pill")
        // The day settles on a read of Today at least 10 seconds after its last answer: closing sooner reads it again.
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label == '1 day streak'")).firstMatch
                .waitForExistence(timeout: 25),
            "Yesterday cleared with a Yes for a friend: the streak should go up once the day settles")
        // Then the dark chip says so, under the header (specs/008-stars-streak, "Finishing the check-in"). Break: Today
        // not reading `finished`, or the moment waiting on something that never comes.
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ' cleared, 1 day streak'"))
                .firstMatch.waitForExistence(timeout: 5),
            "Back on Today after the check-in, the chip should say the day cleared")
        attachScreenshot(named: "6-finished")
        theStreakChipOpensTheMonth(app)

        // Two days away: the check-in asks about both.
        staging(app, "Fill Today with samples", until: "Go back to Today")
        staging(app, "Next day", until: "It's now", times: 2)
        app.terminate()
        app.launchArguments = ["-appearance", "light"]
        app.launch()
        XCTAssertTrue(
            app.staticTexts["Welcome back. Did these happen?"].waitForExistence(timeout: 20),
            "After days away the check-in should say Welcome back")
        attachScreenshot(named: "4-several-days")
    }

    /// Settings' staging row whose title begins with `row`, tapped `times` times, each time waiting for a new answer
    /// with `said` in it; then back out of Settings.
    @MainActor
    private func staging(_ app: XCUIApplication, _ row: String, until said: String, times: Int = 1) {
        app.buttons.matching(NSPredicate(format: "label == 'Menu'")).allElementsBoundByIndex.first { $0.isHittable }?
            .tap()
        app.buttons["Settings"].tap()
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Settings should have \(row)")
        var last = ""
        for _ in 0..<times {
            button.tap()
            let answer = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ AND label != %@", said, last)).firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 15), "\(row) should say \(said)")
            last = answer.label
        }
        app.buttons["Back"].tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5), "Back should leave Settings")
    }

    /// Taps Yes on every row, scrolling the sheet, until the footer is Back to Today. Only Yes buttons above the
    /// footer, so a tap never lands on it.
    @MainActor
    private func answerEveryRowYes(_ app: XCUIApplication) {
        let footer = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Finish later'")).firstMatch
        // The sheet's own scroll view: its title scrolls away, so swipe on what holds it.
        let sheet = app.scrollViews.containing(NSPredicate(format: "label == 'Did these happen yesterday?'")).firstMatch
        for _ in 0..<6 where !app.buttons["Back to Today"].exists {
            for yes in app.buttons.matching(NSPredicate(format: "label == 'Yes'")).allElementsBoundByIndex
            where yes.isHittable && !yes.isSelected && yes.frame.maxY < footer.frame.minY {
                yes.tap()
            }
            sheet.swipeUp()
        }
    }

    /// The tab bar's Today, once the tab bar can be tapped.
    @MainActor
    private func backToToday(_ app: XCUIApplication) {
        let deadline = Date.now.addingTimeInterval(10)
        var tab: XCUIElement?
        while Date.now < deadline {
            tab = app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
                .filter(\.isHittable).max { $0.frame.minY < $1.frame.minY }
            if tab != nil { break }
            sleep(1)
        }
        XCTAssertNotNil(tab, "The tab bar should have Today")
        tab?.tap()
        sleep(1)
    }

    /// Adds friends from the empty Today, then Friends' + (Close friends each).
    @MainActor
    private func addFriends(_ app: XCUIApplication, _ names: [String]) {
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        for (index, name) in names.enumerated() {
            let deadline = Date.now.addingTimeInterval(20)
            var onScreen: XCUIElement?
            while onScreen == nil && Date.now < deadline {
                onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
                if onScreen == nil { sleep(1) }
            }
            XCTAssertNotNil(onScreen, "Add a friend should be on screen (friend \(index + 1))")
            onScreen?.tap()
            XCTAssertTrue(app.textFields["First name"].waitForExistence(timeout: 5))
            // The sheet puts the keyboard on First name as it appears. Typing before the field has it can lose the
            // name, so the test waits for the focus, types, and sees the name in the field before pressing the
            // keyboard's next key (it covers the sheet's Next). No retry: a step that doesn't work fails here.
            let field = app.textFields["First name"]
            wait(
                for: [expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)],
                timeout: 5)
            field.typeText(name)
            wait(for: [expectation(for: NSPredicate(format: "value == %@", name), evaluatedWith: field)], timeout: 5)
            field.typeText("\n")
            let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
            close.tap()
            app.buttons["Add \(name)"].tap()
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
        }
    }

    private func attachScreenshot(named name: String) {
        // Lets a tapped button's highlight fade, so the screenshot shows the chosen answer as it stays.
        Thread.sleep(forTimeInterval: 0.8)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Main spec F7: tapping the streak chip opens the streak sheet: the streak, this month with today ringed, never
    /// miss twice, and the next milestone. Its Stars row opens the stars sheet in its place. Break: the chip or the row
    /// opening nothing, or the sheet stuck on its spinner (GET /v1/streak not read).
    @MainActor
    private func theStreakChipOpensTheMonth(_ app: XCUIApplication) {
        app.buttons["streak-chip"].firstMatch.tap()
        let any = app.descendants(matching: .any)
        let milestone = any.matching(NSPredicate(format: "label == 'Next milestone, 3 days'")).firstMatch
        XCTAssertTrue(milestone.waitForExistence(timeout: 10), "The streak chip should open the streak sheet")
        XCTAssertTrue(any.matching(NSPredicate(format: "label ENDSWITH ', today'")).firstMatch.exists, "Today ringed")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'Never miss twice'")).firstMatch.exists)
        attachScreenshot(named: "7-streak-sheet")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(milestone.waitForNonExistence(timeout: 5), "A swipe down should close the streak sheet")

        app.buttons["streak-chip"].firstMatch.tap()
        let stars = app.buttons["Stars"].firstMatch
        XCTAssertTrue(stars.waitForExistence(timeout: 10), "The streak sheet should have a Stars row")
        stars.tap()
        let week = any.matching(NSPredicate(format: "label BEGINSWITH 'This week, '")).firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 10), "The Stars row should open the stars sheet")
        attachScreenshot(named: "8-stars-sheet")
        week.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(week.waitForNonExistence(timeout: 5), "Dragged down, the stars sheet should close")
    }
}
