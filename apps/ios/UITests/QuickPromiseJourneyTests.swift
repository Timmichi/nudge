import XCTest

/// A quick new promise (`specs/014-quick-promise`; board "Exploring · a faster new promise"), through the real app
/// against `pnpm dev`, run by hand with the "Nudge Journeys" scheme like the other journeys. The simulator needs its
/// on-screen keyboard (I/O › Keyboard › Connect Hardware Keyboard off).
final class QuickPromiseJourneyTests: XCTestCase {
    /// Spec 014, points 2 to 4: ＋ Promise on Today opens on "Who's it for?" with the keyboard up; typing "jeu" and
    /// Return picks Jeun, and the keyboard stays for What; Promise it makes it. Break: the sheet opening without the
    /// keyboard, Return not taking the ringed face, the keyboard dropping between Who and What, or Me left beside a
    /// friend.
    @MainActor
    func testReturnPicksWhoAndTheKeyboardStaysForWhat() throws {
        let app = try launchWithJeun()
        tab(app, "Today")
        let plus = app.buttons["New promise"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "＋ Promise should be on Today")
        plus.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "A new promise should open with the keyboard up")
        XCTAssertTrue(app.staticTexts["Tap a face or type a name. Return picks Me."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Me"].exists, "Me should be first among the faces")
        XCTAssertTrue(app.buttons["Jeun"].exists, "Jeun should be among the faces")
        attachScreenshot(named: "1-who")

        app.typeText("jeu")
        XCTAssertTrue(app.staticTexts["Tap a face or type a name. Return picks Jeun."].waitForExistence(timeout: 3))
        app.typeText("\n")
        XCTAssertTrue(
            app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3),
            "Return should pick Jeun")
        XCTAssertTrue(keyboard.exists, "The keyboard should stay up from Who to What")
        XCTAssertFalse(app.buttons["Me"].exists, "Picking a friend should hide Me")
        attachScreenshot(named: "2-what")

        app.typeText("Dinner")
        app.buttons["keyboard-strip-hide"].tap()
        app.buttons["Promise it"].tap()
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should make it and close")
    }

    /// Spec 3 and 4: Me and friends never mix, and a tap on a face leaves the keyboard up. Tapping Me hides the friends;
    /// tapping it again brings them back. Break: friends left on screen with Me picked, not coming back, or the tap
    /// putting the keyboard away (the sheet's tap-outside catcher taking it).
    @MainActor
    func testMeHidesTheFriendsUntilTappedAgain() throws {
        let app = try launchWithJeun()
        tab(app, "Today")
        app.buttons["New promise"].tap()
        let me = app.buttons["Me"]
        XCTAssertTrue(me.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "It should open with the keyboard up")
        me.tap()
        XCTAssertTrue(app.buttons["Jeun"].waitForNonExistence(timeout: 3), "Picking Me should hide the friends")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "A tap on a face should leave the keyboard up")
        me.tap()
        XCTAssertTrue(app.buttons["Jeun"].waitForExistence(timeout: 3), "Tapping Me again should bring them back")
    }

    @MainActor
    private func launchWithJeun() throws -> XCUIApplication {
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
        app.textFields["First name"].typeText("Jeun\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jeun"].tap()
        XCTAssertTrue(app.buttons["Jeun"].waitForExistence(timeout: 10), "Jeun should be in the list")
        return app
    }

    /// Taps a tab: the lowest button with its name (Today's day card is called Today too).
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(button, "The tab bar should have \(name)")
        button?.tap()
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
