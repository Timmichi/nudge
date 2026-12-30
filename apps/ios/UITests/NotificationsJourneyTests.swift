import XCTest

/// Settings › Notifications (specs/012-reminders, spec 10) through the real app against `pnpm dev`, run by hand with the
/// "Nudge Journeys" scheme like the other journeys.
final class NotificationsJourneyTests: XCTestCase {
    /// Break: the Notifications row missing from Settings, the page not reading your choices, or a switch that only
    /// changes on screen, so it's back on the next time you open the page and the 6 PM one still comes.
    @MainActor
    func testASwitchTurnedOffStaysOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        openNotifications(app)

        let dueToday = app.switches["Due today"]
        XCTAssertTrue(dueToday.waitForExistence(timeout: 10), "The page should show Due today")
        XCTAssertEqual(dueToday.value as? String, "1", "Due today starts on (the default)")
        XCTAssertTrue(app.descendants(matching: .any)["Evening review time"].exists, "Evening review has its time")
        attachScreenshot(app, named: "all-on")
        dueToday.switches.firstMatch.tap()
        XCTAssertEqual(dueToday.value as? String, "0")
        sleep(1)

        app.buttons["Back"].firstMatch.tap()
        app.buttons["Notifications"].tap()
        XCTAssertTrue(dueToday.waitForExistence(timeout: 10))
        XCTAssertEqual(dueToday.value as? String, "0", "Due today stays off: the server saved it")
        attachScreenshot(app, named: "one-off")

        // Back on, so the next run starts from the defaults.
        dueToday.switches.firstMatch.tap()
        sleep(1)
    }

    /// specs/012-reminders, decision 7 (Tim, 2026-12-28): iOS asks to allow notifications right after your first friend
    /// with a rhythm is added. Needs a phone that was never asked: uninstall Nudge Staging from the simulator first.
    /// Break: the question at launch or never, or on top of the add-friend sheet.
    @MainActor
    func testIOSAsksAfterTheFirstFriendWithARhythm() throws {
        let app = XCUIApplication()
        addJane(app)
        XCTAssertFalse(dontAllow.exists, "iOS shouldn't ask before the friend is saved")
        app.buttons["Add Jane"].tap()

        XCTAssertTrue(dontAllow.waitForExistence(timeout: 10), "iOS should ask after the save (uninstall first)")
        XCTAssertFalse(app.buttons["Add Jane"].exists, "The add-friend sheet should be closed under the question")
        attachScreenshot(app, named: "ask-after-friend")
        dontAllow.tap()
    }

    /// The same after your first promise, here with a friend who has no rhythm, so adding them asks nothing. Needs a
    /// phone that was never asked, like the one above. Break: a friend with no rhythm asking, a promise made on its
    /// sheet never asking, or the question on top of that sheet.
    @MainActor
    func testIOSAsksAfterTheFirstPromise() throws {
        let app = XCUIApplication()
        fillInAPromise(app)
        promiseItAndExpectTheQuestion(app, screenshot: "ask-after-promise")
    }

    /// The same when the first promise repeats, which is saved its own way (`RegularCalls.makeNew`). Break: only a
    /// one-time promise asking.
    @MainActor
    func testIOSAsksAfterAFirstPromiseThatRepeats() throws {
        let app = XCUIApplication()
        fillInAPromise(app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Repeats'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["How it repeats"].waitForExistence(timeout: 5), "The repeats tray should open")
        // Once the tray is still: a tap while it moves is lost.
        sleep(1)
        app.buttons["Every day"].tap()
        app.buttons["Keep it"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["How it repeats"].waitForNonExistence(timeout: 5), "✓ should close the tray")
        sleep(1)
        promiseItAndExpectTheQuestion(app, screenshot: "ask-after-repeating-promise")
    }

    /// Adds Jane with no rhythm, then a promise for them, up to Promise it: Dinner, tomorrow at 7 PM.
    @MainActor private func fillInAPromise(_ app: XCUIApplication) {
        addJane(app)
        app.buttons["Change"].tap()
        // No rhythm opens under the Add button, where a tap would miss it.
        app.swipeUp()
        app.buttons["No rhythm"].tap()
        XCTAssertTrue(app.staticTexts["Catch up: no rhythm"].waitForExistence(timeout: 3), "No rhythm should be picked")
        app.buttons["Add Jane"].tap()
        XCTAssertTrue(app.buttons["Jane"].waitForExistence(timeout: 10), "Jane should be in the list")
        XCTAssertFalse(dontAllow.waitForExistence(timeout: 3), "A friend with no rhythm shouldn't ask")

        // The tab bar's Today: the lowest button with that name.
        app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
        let plus = app.buttons["New promise"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "＋ Promise should be on Today")
        plus.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard should come up")
        app.typeText("jan\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        app.typeText("Dinner\n")
        XCTAssertTrue(app.textFields["Day"].waitForExistence(timeout: 3), "Return should go from What to Day")
        app.typeText("tom\n")
        XCTAssertTrue(app.textFields["Time"].waitForExistence(timeout: 3), "Return should go from Day to Time")
        app.typeText("7p\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "Return on Time puts the keyboard away")
    }

    @MainActor private func promiseItAndExpectTheQuestion(_ app: XCUIApplication, screenshot: String) {
        XCTAssertFalse(dontAllow.exists, "iOS shouldn't ask before the promise is made")
        app.buttons["Promise it"].tap()
        XCTAssertTrue(dontAllow.waitForExistence(timeout: 10), "iOS should ask once the promise is made")
        XCTAssertFalse(app.buttons["Promise it"].exists, "The promise's sheet should be closed under the question")
        attachScreenshot(app, named: screenshot)
        dontAllow.tap()
    }

    /// iOS's question is iOS's own, not the app's.
    @MainActor private var dontAllow: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
    }

    /// Signs in as someone new and fills in a close friend, Jane, up to Add Jane.
    @MainActor private func addJane(_ app: XCUIApplication) {
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        // The empty Today's Add a friend: the one on screen (another can sit off it, behind the frame).
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        while !addFriend.allElementsBoundByIndex.contains(where: { $0.isHittable }) && Date.now < deadline { sleep(1) }
        addFriend.allElementsBoundByIndex.first { $0.isHittable }?.tap()
        app.textFields["First name"].typeText("Jane\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
    }

    @MainActor private func openNotifications(_ app: XCUIApplication) {
        let menu = app.buttons.matching(NSPredicate(format: "label == 'Menu'"))
        let deadline = Date.now.addingTimeInterval(20)
        while !menu.allElementsBoundByIndex.contains(where: { $0.isHittable }) && Date.now < deadline { sleep(1) }
        menu.allElementsBoundByIndex.first { $0.isHittable }?.tap()
        app.buttons["Settings"].tap()
        let row = app.buttons["Notifications"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Settings should have Notifications")
        row.tap()
    }

    @MainActor private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
