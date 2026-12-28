import XCTest

/// The morning check-in through the real app and server (specs/008-stars-streak, "The morning check-in"; board "How did
/// yesterday go?"), run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like the other journeys. Settings' staging rows make the days:
/// samples on Today, then Next day.
final class CheckInJourneyTests: XCTestCase {
    // Break: the sheet not opening by itself once something waits, closing with a swipe, Open Today on before every
    // question has an answer, Let it go not saying what it costs first, a server that refuses what the sheet sends, or
    // the sheet back after it was all answered.
    @MainActor
    func testTheCheckInAsksAboutYesterday() throws {
        let app = XCUIApplication()
        // Light or dark, and the text size, are the simulator's own, so one journey checks them all.
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        addFriends(app, ["Priya", "Noah", "Leo"])
        backToToday(app)
        // Priya's run and basketball for today, Noah due today and Leo due yesterday: four questions tomorrow, back to
        // Leo's day.
        staging(app, "Fill Today with samples", until: "Go back to Today")
        staging(app, "Next day", until: "It's now")

        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'What happened since'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20), "It should open by itself once yesterday waits")
        XCTAssertTrue(
            app.staticTexts["What you did counts for that day."].exists, "It should say what a late answer does")
        let openToday = app.buttons["Open Today"]
        XCTAssertFalse(openToday.isEnabled, "Nothing picked yet: Open Today is off")
        XCTAssertFalse(app.buttons["Finish later"].exists, "It stays until it's answered")
        attachScreenshot(named: "1-open")
        title.swipeDown(velocity: .fast)
        sleep(1)
        XCTAssertTrue(title.isHittable, "A swipe down shouldn't close it")

        // Noah was due: what you did takes the place of Did it. Then the rest, one of them let go.
        tap(app, "Did it", inRow: "Catch up with Noah")
        attachScreenshot(named: "2-what-you-did")
        tap(app, "Texted, 10 stars", inRow: "Catch up with Noah")
        // Leo waited two days, so Leo's row asks which one. The pretend today is tomorrow: today is its yesterday.
        tap(app, "Did it", inRow: "Catch up with Leo")
        tap(app, "Texted, 10 stars", inRow: "Catch up with Leo")
        XCTAssertFalse(openToday.isEnabled, "Leo's day isn't picked yet")
        let yesterday = Date.now.addingTimeInterval(-3 * 3600).formatted(.dateTime.weekday(.abbreviated))
        tap(app, yesterday, inRow: "Catch up with Leo")
        app.buttons["I didn’t do the rest"].tap()
        XCTAssertTrue(openToday.isEnabled, "Every question has an answer")
        attachScreenshot(named: "3-answered")
        app.buttons["Let it go"].firstMatch.tap()
        let warning = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Priya shows Drifting'")).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "Let it go should say what it costs before you send")
        attachScreenshot(named: "4-let-it-go")

        openToday.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10), "Open Today should open Today")
        sleep(2)
        attachScreenshot(named: "5-today")
        // Away and back: answered once, it doesn't ask again.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(title.waitForExistence(timeout: 5), "Nothing is left to ask")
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

    /// One answer in the row of the question called `question`.
    @MainActor
    private func tap(_ app: XCUIApplication, _ answer: String, inRow question: String) {
        let row = app.otherElements.containing(NSPredicate(format: "label == %@", question))
            .containing(NSPredicate(format: "label == %@", answer)).allElementsBoundByIndex
            .min { $0.frame.height < $1.frame.height }
        XCTAssertNotNil(row, "\(question) should offer \(answer)")
        guard let button = row?.buttons[answer] else { return }
        // Large text puts some rows out of sight. Scroll there first and let the list stop: a tap on a list that's
        // still moving only stops it, for a person too.
        for _ in 0..<4 where !button.isHittable {
            if button.frame.midY > app.frame.midY { app.swipeUp() } else { app.swipeDown() }
            sleep(1)
        }
        button.tap()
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
        attachScreenshot(named: "6-flame-page")
        app.buttons.matching(NSPredicate(format: "label ENDSWITH ' stars' AND identifier != 'streak-pill'"))
            .firstMatch.tap()
        let week = any.matching(NSPredicate(format: "label BEGINSWITH 'This week, '")).firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 5), "The star's tile should show the week's stars")
        XCTAssertFalse(milestone.exists, "The flame's side should be gone")
        attachScreenshot(named: "7-stars-picked")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(week.waitForNonExistence(timeout: 5), "A swipe down should close the page")
    }
}
