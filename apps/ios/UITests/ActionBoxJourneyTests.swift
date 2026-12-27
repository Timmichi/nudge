import XCTest

/// The box docked on the keyboard (spec 009), on sample Today data, with no server: run by hand with the
/// "Nudge Journeys" scheme, like the other journeys. The simulator needs its on-screen keyboard (I/O › Keyboard ›
/// Connect Hardware Keyboard off), since the box is measured against it.
final class ActionBoxJourneyTests: XCTestCase {
    /// Tim, 2026-12-16 ("This looks better for sure"; `specs/014-quick-promise`): on Today, ＋ Promise, ＋ Reminder
    /// and ＋ Note sit above the action bar without opening the box. (Sample Today's ＋ Promise opens nothing; the new
    /// promise card has its own journey.) Break: the chips only inside the box again, drawn under the bar, or leaving the
    /// reminders tray open behind what they open.
    @MainActor
    func testTodayShowsTheMakeChipsAboveTheBar() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-today.heldOnce", "YES", "-today.pagedOnce", "YES", "-appearance", "light"]
        app.launch()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let promise = app.buttons["New promise"]
        XCTAssertTrue(promise.isHittable, "＋ Promise should show on Today with the box closed")
        XCTAssertTrue(app.buttons["New reminder"].isHittable, "＋ Reminder should show on Today")
        XCTAssertTrue(app.buttons["New note"].isHittable, "＋ Note should show on Today")
        XCTAssertLessThan(promise.frame.maxY, bar.frame.minY, "The chips should sit above the action bar")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The chips show without the keyboard")
        attachScreenshot(named: "today-chips")

        // A chip closes the reminders tray (from /code-review on #501): what it opens never shows over the tray.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reminders")).firstMatch.tap()
        let tray = app.staticTexts["Nothing to remember today."]
        XCTAssertTrue(tray.waitForExistence(timeout: 5), "The reminders button should open the tray")
        app.buttons["New note"].tap()
        XCTAssertTrue(tray.waitForNonExistence(timeout: 5), "A chip should close the reminders tray")
    }

    /// Tim, 2026-12-15: "The text bubble should be bigger, like a normal text bubble size… it should expand once we get
    /// to the halfway point." Empty, the box is two lines tall; long words grow it up to half the room above the
    /// keyboard, then it scrolls, with send still in its corner.
    /// Break: the box back to one line when empty, or stopping at five lines, or growing past half the room.
    @MainActor
    func testTheBoxIsRoomyAndGrowsToHalfTheRoom() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-today.heldOnce", "YES", "-today.pagedOnce", "YES", "-appearance", "light"]
        app.launch()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        bar.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "The box should bring the keyboard up")
        let chip = app.buttons.matching(identifier: "suggestion").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot(named: "box-empty")

        // The box runs from 8 pt under the suggestions to 8 pt under its button, which sits in its bottom-right corner.
        // The suggestions go once you type, so its top is measured from its words, which start as far below it as now.
        let button = app.buttons.matching(NSPredicate(format: "label IN {'Talk instead', 'Send'}")).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        // Not by its placeholder, which goes once there are words in the box.
        let field = app.textFields.firstMatch
        let above = field.frame.minY - chip.frame.maxY
        XCTAssertGreaterThan(above, 0, "The words should start under the suggestions")
        func boxHeight() -> CGFloat { button.frame.maxY - field.frame.minY + above }
        XCTAssertGreaterThanOrEqual(boxHeight(), 76, "Empty, the box should be about two lines tall")

        // Half the room above the keyboard: from the status bar down to the box's bottom, 8 pt above the keyboard.
        let top = app.statusBars.firstMatch.exists ? app.statusBars.firstMatch.frame.maxY : 54
        let half = (button.frame.maxY + 8 - top) / 2
        app.typeText(String(repeating: "Remind me to bring Sam's jersey to the game on Thursday. ", count: 9))
        // Typing from the test hides the on-screen keyboard for a moment (it types as a hardware keyboard does): wait
        // for it to come back, and for the box to settle on it.
        let back = Date.now.addingTimeInterval(5)
        while !(keyboard.exists && keyboard.isHittable) && Date.now < back { usleep(200_000) }
        XCTAssertTrue(keyboard.isHittable, "The keyboard should be up again after typing")
        sleep(1)
        attachScreenshot(named: "box-long")
        XCTAssertGreaterThan(
            boxHeight(), half - 40, "Long words should grow the box near half the room, past five lines")
        XCTAssertLessThanOrEqual(boxHeight(), half + 1, "The box should stop at half the room, then scroll")
        XCTAssertTrue(app.buttons["Send"].isHittable, "Send should stay in the box's corner")
    }

    /// Every letter of a long message lands where you typed it, with the bubbles floating behind the box: each frame they
    /// draw is a chance to put the cursor back. Real keys, faster than a person's. Break: the box putting the cursor
    /// back a letter as you type on ("Dinner wih Leo t").
    @MainActor
    func testVeryFastTypingKeepsTheLettersInOrder() {
        let app = XCUIApplication()
        app.launchArguments = ["-today", "-today.heldOnce", "YES", "-today.pagedOnce", "YES", "-appearance", "light"]
        app.launch()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        bar.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The box should bring the keyboard up")
        // Long, as a few sentences can come out right by luck.
        let words = String(repeating: "Dinner with Leo at the new ramen place. ", count: 60)
        app.typeText(words)
        XCTAssertEqual(app.textFields.firstMatch.value as? String, words)
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
