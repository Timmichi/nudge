import XCTest

/// A quick new promise (`specs/014-quick-promise`; board "Exploring · a faster new promise"), through the real app
/// against `pnpm dev`, run by hand with the "Nudge Journeys" scheme like the other journeys. The simulator needs its
/// on-screen keyboard (I/O › Keyboard › Connect Hardware Keyboard off).
final class QuickPromiseJourneyTests: XCTestCase {
    /// The spec's example: ＋ Promise on Today opens on "Who's it for?" with the keyboard up; typing "jan" and Return
    /// picks Jane; "Dinner" and Return goes to Day; "tom" and Return takes tomorrow; "7p" and Return takes 7 PM and puts
    /// the keyboard away; Promise it makes it. Return before anything is typed picks nobody. Break: Jane
    /// picked without being chosen, the sheet opening without the keyboard, Return putting the keyboard
    /// away before Time, a typed day or time not taken, or the friend not on the promise.
    @MainActor
    func testReturnWalksWhoWhatDayAndTime() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        let plus = app.buttons["New promise"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "＋ Promise should be on Today")
        plus.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "A new promise should open with the keyboard up")
        XCTAssertTrue(app.staticTexts["Tap a face or type a name."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Me"].exists, "A promise is for a friend: no face for yourself")
        XCTAssertFalse(app.buttons["Promise it"].isEnabled, "Promise it should wait for a friend")
        XCTAssertTrue(app.buttons["Jane"].exists, "Jane should be among the faces")
        attachScreenshot(named: "1-who")
        app.typeText("\n")
        XCTAssertFalse(
            app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 2),
            "Return with nothing typed should pick nobody")
        XCTAssertTrue(app.staticTexts["Tap a face or type a name."].exists, "It should still ask for a friend")
        XCTAssertTrue(keyboard.exists, "Return with nothing typed should leave the keyboard up")
        XCTAssertTrue(titleIsEmpty(app, prompt: "Who's it for?"), "Return shouldn't leave a line in the title")

        let dayRow = app.buttons["promise-day"]
        let rowTop = dayRow.frame.minY
        app.typeText("janz")
        XCTAssertTrue(app.staticTexts["Nobody by that name. Tap a face."].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Jane"].exists, "With no match every face should show, so there's one to tap")
        XCTAssertEqual(dayRow.frame.minY, rowTop, "The rows shouldn't move when no name matches")
        app.typeText("\n")
        XCTAssertFalse(
            app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 2),
            "Return with no match should pick nobody")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(app.staticTexts["Tap a face or type a name. Return picks Jane."].waitForExistence(timeout: 3))
        XCTAssertEqual(dayRow.frame.minY, rowTop, "The rows shouldn't move when a name matches")
        app.typeText("\n")
        XCTAssertTrue(
            app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3),
            "Return should pick Jane")
        XCTAssertTrue(keyboard.exists, "The keyboard should stay up from Who to What")
        // The name typed to search goes with the pick (Tim, 2026-12-16: "Jane" stayed as the title).
        XCTAssertTrue(titleIsEmpty(app, prompt: "What will you do for Jane?"), "The pick should clear the name typed")
        attachScreenshot(named: "2-what")

        app.typeText("Dinner\n")
        let day = app.textFields["Day"]
        XCTAssertTrue(day.waitForExistence(timeout: 3), "Return should go from What to Day")
        XCTAssertTrue(keyboard.exists, "The keyboard should stay up from What to Day")
        let more = app.buttons["More days…"]
        XCTAssertTrue(more.exists, "The day picks should be on the keyboard's edge")
        // The picks take the strip's place, with room around them (Tim, 2026-12-16: the hide icon sat over "Sun 27",
        // and the chips touched the strip's edges).
        XCTAssertFalse(app.buttons["keyboard-strip-hide"].exists, "The hide icon shouldn't sit over the day picks")
        XCTAssertGreaterThanOrEqual(
            keyboard.frame.minY - more.frame.maxY, 8, "The day picks should have room between them and the keyboard")
        attachScreenshot(named: "3-day")

        app.typeText("tom\n")
        let time = app.textFields["Time"]
        XCTAssertTrue(time.waitForExistence(timeout: 3), "Return should go from Day to Time")
        XCTAssertTrue(keyboard.exists, "The keyboard should stay up from Day to Time")
        attachScreenshot(named: "4-time")

        app.typeText("7p\n")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "Return on Time should put the keyboard away")
        XCTAssertTrue(app.buttons["7 PM"].exists || app.staticTexts["7 PM"].exists, "Time should be 7 PM")
        attachScreenshot(named: "5-ready")

        XCTAssertEqual(
            app.descendants(matching: .any)["title-words"].label, "Dinner",
            "The promise's words should be Dinner, without the name")
        app.buttons["Promise it"].tap()
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should make it and close")
    }

    /// Spec 3: taking the last face off goes back to Who (Tim, 2026-12-16, "If I unselect June ... it should go back
    /// to 'Who will you do it for'"): no face is ringed until something is typed, Promise it waits, and the
    /// words typed for What come back with the next pick. Break: the sheet staying on What with nobody on it, or the What words lost.
    @MainActor
    func testTakingTheLastFaceOffGoesBackToWho() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        app.buttons["New promise"].tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "A new promise should open with the keyboard up")
        XCTAssertTrue(app.buttons["Jane"].waitForExistence(timeout: 5))
        app.typeText("jan")
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        app.typeText("Dinner")

        app.buttons["Jane"].tap()
        XCTAssertTrue(
            app.staticTexts["Tap a face or type a name."].waitForExistence(timeout: 3),
            "With nobody picked the sheet should be back on Who")
        XCTAssertTrue(titleIsEmpty(app, prompt: "Who's it for?"), "Who should start with nothing typed")
        XCTAssertFalse(app.buttons["Promise it"].isEnabled, "Promise it should wait for someone to be picked")
        XCTAssertTrue(keyboard.exists, "Taking a face off should leave the keyboard up")
        attachScreenshot(named: "back-to-who")

        app.typeText("jan")
        XCTAssertTrue(app.staticTexts["Tap a face or type a name. Return picks Jane."].waitForExistence(timeout: 3))
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        XCTAssertEqual(
            app.descendants(matching: .any)["sheet-title-field"].value as? String, "Dinner",
            "The words typed for What should come back with the pick")
        attachScreenshot(named: "words-back")
    }

    /// Spec 5: a tap on a day pick takes that day and goes on to Time, keyboard up; Return on Time with nothing typed
    /// keeps a time already on the card, as Day keeps its day. Break: the tap putting the keyboard away, or the walk
    /// quietly emptying a time set with the wheel, with nothing typed or with a typo (/code-review on the sheet,
    /// Claude review on #511).
    @MainActor
    func testAPickTapKeepsTheKeyboardAndReturnKeepsTheTime() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        app.buttons["New promise"].tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "A new promise should open with the keyboard up")
        app.typeText("jan")
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        // Return on an empty What does nothing, and leaves no blank line in the title (Claude review on #511).
        app.typeText("\n")
        app.typeText("Gym")
        XCTAssertEqual(
            app.descendants(matching: .any)["sheet-title-field"].value as? String, "Gym",
            "Return on an empty What shouldn't leave a line before the words")
        app.buttons["keyboard-strip-hide"].tap()
        app.buttons["Pick a time"].tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "Pick a time should open the wheel's page")
        wheel.adjust(toPickerWheelValue: "7")
        app.buttons["Choose 7 PM"].tap()
        let sevenPM = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '7 PM'")).firstMatch
        XCTAssertTrue(sevenPM.waitForExistence(timeout: 5), "The card should say 7 PM")

        app.descendants(matching: .any)["title-words"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping the title should bring the keyboard up")
        app.typeText("\n")
        let tomorrow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tomorrow'")).firstMatch
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 3), "Return should go to Day, with its picks")
        tomorrow.tap()
        XCTAssertTrue(app.textFields["Time"].waitForExistence(timeout: 3), "Tapping a day should go on to Time")
        XCTAssertTrue(keyboard.exists, "A tap on a day pick should leave the keyboard up")
        // Words that aren't a time: Return keeps the row open, as Day does (Claude review on #511).
        app.typeText("xyz\n")
        XCTAssertTrue(keyboard.exists, "Return on words that aren't a time should keep the keyboard up")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        app.typeText("\n")
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "Return on Time should put the keyboard away")
        XCTAssertTrue(sevenPM.waitForExistence(timeout: 3), "Return on Time with nothing typed should keep 7 PM")
    }

    /// Tim, 2026-12-23 ("any slight downward movement just takes the keyboard away"): swiping along the day picks moves
    /// them and leaves the keyboard up, even when the finger drifts down onto the keys. Break: the keyboard, and the
    /// picks with it, going mid-swipe.
    @MainActor
    func testSwipingTheDayPicksKeepsTheKeyboard() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        app.buttons["New promise"].tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "A new promise should open with the keyboard up")
        app.typeText("jan")
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        app.typeText("Dinner\n")
        let tomorrow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tomorrow'")).firstMatch
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 3), "Return should go to Day, with its picks")
        // A fixed spot on the screen: a coordinate taken from the pick itself moves away with it.
        let spot = CGVector(dx: 200, dy: tomorrow.frame.midY - app.frame.minY)
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(spot)
        for down in [30.0, 70, 140] {
            for velocity in [XCUIGestureVelocity.slow, .fast] {
                let before = tomorrow.frame.minX
                start.press(
                    forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: -110, dy: down)),
                    withVelocity: velocity, thenHoldForDuration: 0.1)
                XCTAssertFalse(
                    keyboard.waitForNonExistence(timeout: 1), "A swipe \(down) points down should leave the keyboard up"
                )
                XCTAssertTrue(app.textFields["Day"].exists, "The Day row should still be typed in")
                // Only a swipe that goes further across than down has to move them.
                if down < 110 {
                    XCTAssertLessThan(tomorrow.frame.minX, before, "The swipe should move the picks")
                }
                start.withOffset(CGVector(dx: -120, dy: 0)).press(
                    forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: 160, dy: 0)))
            }
        }
        attachScreenshot(named: "picks-swiped")
        // Straight down from the title still puts it away.
        let title = app.descendants(matching: .any)["title-words"].firstMatch
        let top = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        top.press(forDuration: 0.02, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "A drag down the sheet should still put it away")
    }

    @MainActor
    private func launchWithJane() throws -> XCUIApplication {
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
        app.textFields["First name"].typeText("Jane\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jane"].tap()
        XCTAssertTrue(app.buttons["Jane"].waitForExistence(timeout: 10), "Jane should be in the list")
        // The add-friend sheet gone first: a tab tapped while it slides away isn't hittable, and the tap's scroll to it
        // once opened the drawer instead of Today.
        XCTAssertTrue(app.buttons["Add Jane"].waitForNonExistence(timeout: 10), "The add-friend sheet should close")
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

    /// Spec 5, Time (Tim, 2026-12-16: "If it's set at 6 pm, it's actually not set at 6 pm"): the button under the wheel
    /// says the time it sets, and Back sets none. Break: the card saying another time than the one chosen, or Back or
    /// Remove the time leaving one on.
    @MainActor
    func testChoosingATimeSetsTheOneShown() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        app.buttons["New promise"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "It should open with the keyboard up")
        app.typeText("jan")
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        app.typeText("Gym")
        app.buttons["keyboard-strip-hide"].tap()
        let pick = app.buttons["Pick a time"]
        let choose = app.buttons["Choose 6 PM"]
        pick.tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "With no time yet, the wheel starts at 6 PM")
        app.buttons["sheet-back"].tap()
        XCTAssertTrue(pick.waitForExistence(timeout: 3), "Back should set no time")
        pick.tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
        let sixPM = app.buttons["6 PM"]
        XCTAssertTrue(sixPM.waitForExistence(timeout: 3), "The card should say the time chosen")
        attachScreenshot(named: "chose-6pm")
        sixPM.tap()
        // The page slid in first: a tap on its way there misses the button (seen on a busy Mac, 2026-12-27).
        XCTAssertTrue(app.buttons["Remove the time"].waitForExistence(timeout: 5))
        sleep(1)
        app.buttons["Remove the time"].tap()
        XCTAssertTrue(pick.waitForExistence(timeout: 3), "Remove the time should leave no time")
    }

    /// Spec 8 (Tim, 2026-12-16: "Hey, this sounds like X ... Do you want to change it to a give?"): words that sound
    /// like another kind than Counts as says get a quiet line under the card, and one tap switches it. Break: no line
    /// for "Give him a gift" counting as Meet up, the kind switched by itself, or the line back on the made promise
    /// whose kind was picked by hand (/code-review: a sheet opened again forgot the hand pick).
    @MainActor
    func testCountsAsNoticesTheWords() throws {
        let app = try launchWithJane()
        tab(app, "Today")
        app.buttons["New promise"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "It should open with the keyboard up")
        XCTAssertTrue(app.buttons["Jane"].waitForExistence(timeout: 5))
        app.typeText("jan")
        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["Only you see this. Nobody on it is told."].waitForExistence(timeout: 3))
        app.typeText("Give him a gift")
        app.buttons["keyboard-strip-hide"].tap()
        let countsAs = { (kind: String) in
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Counts as' AND label CONTAINS %@", kind))
                .firstMatch
        }
        let line = app.buttons["sounds-like"]
        XCTAssertTrue(line.waitForExistence(timeout: 3), "Gift words counting as Meet up should get the line")
        XCTAssertEqual(line.label, "Sounds like a gift · Count it as Give")
        XCTAssertTrue(countsAs("Meet up").exists, "Nothing should switch by itself")
        attachScreenshot(named: "sounds-like")
        line.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 3), "The line should go once switched")
        XCTAssertTrue(countsAs("Give").waitForExistence(timeout: 3), "One tap should make it count as Give")

        // Meet up picked by hand: the line stays away, here and on the made promise's own sheet.
        countsAs("Give").tap()
        app.buttons["Meet up · 40 stars"].tap()
        XCTAssertTrue(countsAs("Meet up").waitForExistence(timeout: 3), "The menu should make it count as Meet up")
        XCTAssertFalse(line.exists, "A kind picked by hand should stop the line")
        app.buttons["Promise it"].tap()
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should make it and close")
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Give him a gift'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "The promise should be on Today")
        bubble.tap()
        XCTAssertTrue(app.descendants(matching: .any)["title-words"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(line.exists, "The made promise's sheet shouldn't offer a kind already picked")
    }

    /// The title's field holds nothing: XCUITest reads an empty field as its prompt.
    private func titleIsEmpty(_ app: XCUIApplication, prompt: String) -> Bool {
        let words = app.descendants(matching: .any)["sheet-title-field"].value as? String ?? ""
        return words.isEmpty || words == prompt
    }

    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
