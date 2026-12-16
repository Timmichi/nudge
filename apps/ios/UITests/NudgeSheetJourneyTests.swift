import XCTest

/// A nudge's sheet, edited in place (specs/013-edit-in-place), through the real app against `pnpm dev`, run by hand with
/// the "Nudge Journeys" scheme like the other journeys. Settings' "Fill Today with samples" makes the nudges.
final class NudgeSheetJourneyTests: XCTestCase {
    /// Break: the WHAT box or Save and Cancel coming back, the pencil or the dice missing after the title, a change to
    /// Details not saving by itself, or Undo not putting it back.
    @MainActor
    func testANudgesSheetEditsInPlace() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        // Two friends: the samples' rhythm nudge shows for the second.
        addFriends(app, ["Priya", "Noah"])
        fillTodayWithSamples(app)

        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Ask how the week went'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "The sample rhythm nudge should be on Today")
        bubble.tap()
        let title = app.descendants(matching: .any)["title-words"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the nudge should open its sheet")
        sleep(2)
        attachScreenshot(named: "rhythm-nudge")
        XCTAssertEqual(title.label, "Ask how the week went")
        XCTAssertTrue(app.buttons["title-pencil"].isHittable, "The pencil should follow the words")
        let dice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New idea'")).firstMatch
        XCTAssertTrue(dice.isHittable, "The dice should follow the pencil")
        XCTAssertLessThan(app.buttons["title-pencil"].frame.maxX, dice.frame.minX, "The dice come after the pencil")
        XCTAssertFalse(app.buttons["Save"].exists, "Edit in place has no Save")
        // While the words are being typed the dice wait, as the pencil does (code review, 2026-12-16): tapped then,
        // the keyboard went first and closed their menu before it opened.
        app.buttons["title-pencil"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The pencil should bring the keyboard up")
        XCTAssertFalse(dice.exists, "The dice should wait while the words are typed")
        app.buttons["keyboard-strip-hide"].tap()
        XCTAssertTrue(waitUntil { dice.isHittable }, "The dice should be back once the keyboard goes")
        // Doing it renews Noah's rhythm, so the sheet says so under the title, as a promise's does (Tim, 2026-12-16).
        XCTAssertTrue(
            app.staticTexts["Renews your rhythm with Noah"].exists, "The rhythm nudge should say it renews the rhythm")

        // Details typed, the keyboard put away: it saves by itself, and Undo takes it back.
        // Details is the sheet's only text field while the title isn't being edited; the samples fill it.
        let details = app.textFields.firstMatch
        let before = details.value as? String
        details.tap()
        // On the keyboard's own keys: typeText types as a hardware keyboard, which hides the simulator's keyboard (so
        // the words save) and brings it back a moment later.
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "Tapping Details should bring the keyboard up")
        for key in ["H", "i"] { app.keys[key].tap() }
        let hide = app.buttons["keyboard-strip-hide"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "The keyboard should have the strip on its top edge")
        hide.tap()
        XCTAssertTrue(waitUntil { !app.keyboards.firstMatch.exists }, "The strip's icon should put the keyboard away")
        let undo = app.buttons["saved-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "Details should save by themselves, with Undo")
        attachScreenshot(named: "saved")
        XCTAssertTrue(app.buttons["Did it"].isHittable, "The answers should stay while it saves")
        undo.tap()
        XCTAssertTrue(
            waitUntil { details.value as? String == before },
            "Undo should take the details back")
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

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
