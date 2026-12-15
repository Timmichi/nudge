import XCTest

/// A sheet's buttons with the keyboard up, through the real app, run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like FriendsJourneyTests.
final class SheetKeyboardJourneyTests: XCTestCase {
    /// Tim, 2026-12-14, on TestFlight: tapping What on a new promise brought the keyboard up, and "Promise it" and
    /// "Cancel" rode up with it onto the fields. Then, 2026-12-15: pinned right on the keyboard's top edge, a tap meant
    /// for a key pressed them. Now, with the keyboard up, they come after the last field, reached by scrolling.
    /// Break: the buttons pinned above the keyboard again; or a field left under them, out of reach.
    @MainActor
    func testTheKeyboardNeverBringsTheButtonsUpWithIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        // The empty Today's Add a friend: the one on screen (another can sit off it, behind the frame).
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        try XCTUnwrap(onScreen, "Should land on Today, with Add a friend").tap()
        app.textFields["First name"].typeText("Jeun")
        app.buttons["Next"].tap()
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jeun"].tap()
        let jeun = app.buttons["Jeun"]
        XCTAssertTrue(jeun.waitForExistence(timeout: 10), "Jeun should be in the list")

        // Tim's steps: Friends → Jeun → Make a promise, then What.
        jeun.press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let what = app.textFields["What will you do?"]
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        sleep(1)
        attachScreenshot(named: "keyboard-down")
        what.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping What should bring the keyboard up")
        what.typeText("Dinner")
        sleep(1)

        // Promise it waits after the fields, below the keyboard's top edge, not on it.
        let promise = app.buttons["Promise it"]
        XCTAssertFalse(promise.isHittable, "Promise it shouldn't sit on the keyboard while typing")
        XCTAssertGreaterThanOrEqual(
            promise.frame.minY, keyboard.frame.minY, "Promise it should come after the fields, not above the keyboard")
        attachScreenshot(named: "keyboard-up")

        // Scrolling brings every field, then the buttons after them, above the keyboard.
        app.swipeUp()
        sleep(1)
        attachScreenshot(named: "keyboard-up-scrolled")
        XCTAssertTrue(promise.isHittable, "Promise it should be tappable once scrolled to")
        // The sheet's own Cancel, under Promise it (the Friends page behind has one of its own).
        let cancel = try XCTUnwrap(
            app.buttons.matching(identifier: "Cancel").allElementsBoundByIndex.first {
                $0.frame.minY >= promise.frame.maxY
            })
        XCTAssertLessThanOrEqual(cancel.frame.maxY, keyboard.frame.minY, "Cancel should be above the keyboard")
        let rows = [
            app.buttons["Add a time"], app.buttons["Counts as Meet up"],
            app.textFields.matching(NSPredicate(format: "placeholderValue == 'Optional'")).element(boundBy: 1),
        ]
        for row in rows {
            XCTAssertTrue(row.isHittable, "\(row) should be tappable once scrolled up")
            XCTAssertLessThanOrEqual(row.frame.maxY, promise.frame.minY, "\(row) should sit above the buttons")
        }
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
