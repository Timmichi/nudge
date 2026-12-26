import XCTest

/// The check-in through the real app and server (specs/008-stars-streak, "The check-in"; boards b3 and b4), run by hand
/// with the "Nudge Journeys" scheme against `pnpm dev`, like the other journeys. Settings' staging rows make the days:
/// samples on Today, then Next day.
final class CheckInJourneyTests: XCTestCase {
    // Break: the sheet not opening by itself once something waits, Let it go not saying what it costs first, Save not
    // saving what's picked, Finish later leaving no way back (the pill under the strip), an answered question counted
    // again, or Back to Today missing once every question has an answer.
    @MainActor
    func testTheCheckInAsksAboutYesterday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriends(app, ["Priya", "Noah", "Leo"])
        backToToday(app)
        // Priya's run and basketball for today, and Noah and Leo due: four questions tomorrow.
        staging(app, "Fill Today with samples", until: "Go back to Today")
        staging(app, "Next day", until: "It's now")

        XCTAssertTrue(
            app.staticTexts["Did you catch up with Noah yesterday?"].waitForExistence(timeout: 20),
            "The check-in should open by itself once yesterday waits")
        let greeting = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Good '")).firstMatch
        XCTAssertTrue(greeting.exists, "It should greet you")
        XCTAssertTrue(app.buttons["Finish later"].exists, "The footer should have Finish later")
        XCTAssertFalse(app.buttons["Save"].isEnabled, "Nothing picked yet: Save is off")
        attachScreenshot(named: "1-open")

        let warning = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Priya shows Drifting'")).firstMatch
        let letItGo = app.buttons["Let it go"].firstMatch
        letItGo.tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "Let it go should say what it costs before you save")
        attachScreenshot(named: "2-let-it-go")
        // The same question's Not yet, right above it; the first on screen answers a due day.
        let notYet = app.buttons.matching(NSPredicate(format: "label == 'Not yet'")).allElementsBoundByIndex
            .last { $0.frame.minY < letItGo.frame.minY }
        try XCTUnwrap(notYet, "A promise's question should have Not yet").tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout: 5), "Another answer should take the warning away")
        app.buttons["Save"].tap()
        let saved = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: app.buttons["Save"])
        wait(for: [saved], timeout: 10)

        app.buttons["Finish later"].tap()
        let pill = app.buttons["3 to answer"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "Three of the four questions are left")
        attachScreenshot(named: "3-after-closing")
        pill.tap()
        XCTAssertTrue(greeting.waitForExistence(timeout: 5), "The pill should open it again")

        answerTheRestYes(app)
        XCTAssertTrue(app.buttons["Back to Today"].waitForExistence(timeout: 10), "All answered: Back to Today")
        attachScreenshot(named: "4-answered")
        app.buttons["Back to Today"].tap()
        XCTAssertTrue(greeting.waitForNonExistence(timeout: 10), "Back to Today should close the check-in")
        XCTAssertFalse(
            app.buttons.matching(NSPredicate(format: "label ENDSWITH ' to answer'")).firstMatch.exists,
            "Nothing left to answer, so no pill")
        thePillOpensTheMonth(app)
    }

    /// Settings' staging row whose title begins with `row`, then an answer with `said` in it; then back out of Settings.
    @MainActor
    private func staging(_ app: XCUIApplication, _ row: String, until said: String) {
        app.buttons.matching(NSPredicate(format: "label == 'Menu'")).allElementsBoundByIndex.first { $0.isHittable }?
            .tap()
        app.buttons["Settings"].tap()
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Settings should have \(row)")
        button.tap()
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", said)).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 15), "\(row) should say \(said)")
        app.buttons["Back"].tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 5), "Back should leave Settings")
    }

    /// Yes to every question still open, scrolling the sheet and saving a few at a time, until the footer is Back to
    /// Today; a due day's Yes also says what you did. Only buttons above the footer, so a tap never lands on it.
    @MainActor
    private func answerTheRestYes(_ app: XCUIApplication) {
        let footer = app.buttons["Save"]
        let sheet = app.scrollViews.containing(NSPredicate(format: "label BEGINSWITH 'Good '")).firstMatch
        for _ in 0..<6 where !app.buttons["Back to Today"].exists {
            for answer in ["Yes, I did", "Yes, it did", "Yes", "Called"] {
                for button in app.buttons.matching(NSPredicate(format: "label == %@", answer)).allElementsBoundByIndex
                where button.isHittable && !button.isSelected && button.frame.maxY < footer.frame.minY {
                    button.tap()
                }
            }
            if footer.exists, footer.isEnabled { footer.tap() }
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

    /// Tapping the pill opens the flame and stars page (boards c3 and c4): this month with today ringed and the next
    /// milestone; the star's tile swaps them for the week's stars, and one swipe down closes it. Break: the pill or the
    /// tile opening nothing, or the page stuck on its spinner.
    @MainActor
    private func thePillOpensTheMonth(_ app: XCUIApplication) {
        // The flame's half: the star's opens the page on the stars.
        app.buttons["streak-pill"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        let any = app.descendants(matching: .any)
        let milestone = any.matching(NSPredicate(format: "label BEGINSWITH 'Next milestone, '")).firstMatch
        XCTAssertTrue(milestone.waitForExistence(timeout: 10), "The pill should open the page")
        XCTAssertTrue(any.matching(NSPredicate(format: "label ENDSWITH ', today'")).firstMatch.exists, "Today ringed")
        attachScreenshot(named: "5-flame-page")
        app.buttons.matching(NSPredicate(format: "label ENDSWITH ' stars' AND identifier != 'streak-pill'"))
            .firstMatch.tap()
        let week = any.matching(NSPredicate(format: "label BEGINSWITH 'This week, '")).firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 5), "The star's tile should show the week's stars")
        XCTAssertFalse(milestone.exists, "The flame's side should be gone")
        attachScreenshot(named: "6-stars-picked")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(week.waitForNonExistence(timeout: 5), "A swipe down should close the page")
    }
}
