import XCTest

/// A promise's own sheet (board "Exploring · one-tap promise and the promise sheet", frames E, F and G), through the
/// real app against `pnpm dev`, run by hand with the "Nudge Journeys" scheme like the other journeys.
final class PromiseSheetJourneyTests: XCTestCase {
    /// Break: the promise's sheet opening at full height with everything on it, New promise opening short or without
    /// the keyboard on What (spec 014, points 2 and 7), the day, time and Counts as rows missing from its card, anything on the card moving when a
    /// time of day is picked, or a swipe up not showing the details and who's on it.
    @MainActor
    func testAPromisesSheetOpensShortAndSwipesUpForTheRest() throws {
        let app = try launchWithJeun()
        // Tim's steps: Friends → Jeun → Make a promise, "Basketball" today; then Today, and tap the bubble.
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        // With Jeun already on it, New promise opens on What at full height with the keyboard on its title (spec 014,
        // points 2 and 7); once the keyboard goes, tapping the title gives it back.
        let what = app.descendants(matching: .any)["title-words"]
        let field = app.descendants(matching: .any)["sheet-title-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet on What")
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 5), "New promise should open with the keyboard")
        sleep(1)
        attachScreenshot(named: "new-promise")
        // New promise is the same glass: What, then the card, then Details.
        XCTAssertTrue(app.buttons["promise-day"].isHittable, "New promise's day row should be in the card")
        XCTAssertTrue(app.buttons["Pick a time"].isHittable, "New promise's Time of day should be in the card")
        XCTAssertTrue(app.staticTexts["Details"].exists, "New promise should open at full height, Details showing")

        // The Day page and Back: the sheet is never shorter than the Day page made it.
        app.buttons["promise-day"].tap()
        let back = app.buttons["sheet-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Change should open the Day page")
        sleep(1)
        let pickTop = back.frame
        back.tap()
        XCTAssertTrue(waitUntil { what.exists || field.exists }, "Back should go back to New promise")
        sleep(1)
        let newTop = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'New promise'")).firstMatch.frame
        // Back's tap area is taller than the eyebrow's line, so their middles are compared.
        XCTAssertLessThanOrEqual(newTop.midY, pickTop.midY + 3, "The sheet shouldn't shrink back after the Day page")

        typeTitle(app, "Basketball")
        app.buttons["keyboard-strip-hide"].tap()
        // The keyboard covers it until now.
        XCTAssertTrue(
            waitUntil { app.buttons["Counts as Meet up"].isHittable },
            "New promise's Counts as should be in the card")
        app.buttons["Promise it"].tap()
        XCTAssertTrue(waitUntil { !app.buttons["Promise it"].exists }, "Promise it should make it and close")
        // The tab at the bottom (the day strip has a "Today" too).
        let tabs = app.buttons.matching(identifier: "Today").allElementsBoundByIndex
        try XCTUnwrap(tabs.max { $0.frame.minY < $1.frame.minY }, "The Today tab should show").tap()
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Basketball'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "The promise should be on Today")
        bubble.tap()

        // Frame E: the words as the title, then one card with the day (locked today), the time and Counts as.
        let title = app.descendants(matching: .any)["title-words"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet")
        sleep(2)
        attachScreenshot(named: "opened")
        XCTAssertEqual(title.label, "Basketball")
        XCTAssertTrue(app.buttons["title-pencil"].isHittable, "The pencil should show after the words")
        let day = app.buttons["promise-day"]
        XCTAssertEqual(day.label, "Today")
        XCTAssertEqual(day.value as? String, "Locked on its day")
        XCTAssertTrue(app.buttons["Pick a time"].isHittable, "Time of day should be in the card")
        XCTAssertTrue(app.buttons["Counts as Meet up"].isHittable, "Counts as should be in the card")
        XCTAssertFalse(app.staticTexts["Details"].exists, "Details should wait for a swipe up")
        let shown = app.buttons["Already showed up"]
        XCTAssertTrue(shown.isHittable)
        let start = shown.frame

        // Edit in place (Tim, 2026-12-16): a tap on a part of the day saves it by itself, "Saved · Undo" on the top line,
        // and nothing on the card moves. An exact time is chosen on its own page, and Undo puts the part back.
        let evening = app.buttons["Evening"]
        let countsAs = app.buttons["Counts as Meet up"].frame
        XCTAssertTrue(app.staticTexts["No reminder"].exists, "With nothing picked there's no reminder")
        evening.tap()
        let undo = app.buttons["saved-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "Evening should save by itself, with Undo")
        XCTAssertFalse(app.buttons["Save"].exists, "Edit in place has no Save")
        XCTAssertTrue(evening.isSelected)
        sleep(1)
        attachScreenshot(named: "evening-saved")
        XCTAssertEqual(shown.frame.minY, start.minY, accuracy: 1, "Already showed up shouldn't move")
        XCTAssertEqual(
            app.buttons["Counts as Meet up"].frame.minY, countsAs.minY, accuracy: 1, "Nothing under it should move")
        app.buttons["Pick a time"].tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "Pick a time should open the wheel's page")
        wheel.adjust(toPickerWheelValue: "7")
        attachScreenshot(named: "what-time")
        app.buttons["Choose 7 PM"].tap()
        let picked = app.buttons["7 PM"]
        XCTAssertTrue(picked.waitForExistence(timeout: 5), "The card should say the time chosen")
        XCTAssertFalse(evening.isSelected, "A time takes the evening's place")
        sleep(1)
        XCTAssertEqual(shown.frame.minY, start.minY, accuracy: 1, "Already showed up should be where it was")
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "The time should save by itself, with Undo")
        undo.tap()
        XCTAssertTrue(waitUntil { !picked.exists && evening.isSelected }, "Undo should put the evening back")

        // Frame F: a swipe up shows Details and who's on it. Quick, since the card, with its faces, is nearly as tall as
        // the screen once the wheel has grown it, so a slow drag this short doesn't open it.
        let grabber = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
        grabber.press(
            forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)),
            withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["Details"].waitForExistence(timeout: 5), "Swiping up should show Details")
        sleep(1)
        attachScreenshot(named: "swiped-up")
        XCTAssertTrue(app.buttons["Add a friend"].isHittable)
        // On its day a friend already on it can't come off (spec F4, "Everyone on a promise"): a tap shows no menu.
        app.otherElements["promise-faces"].buttons["Jeun"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["Remove Jeun"].exists, "On its day Jeun's face shouldn't offer Remove")
        // Who sees it is under the details, a scroll down. The sheet itself stays, so its top is where it was.
        let sheetTop = title.frame.minY - 50
        app.swipeUp()
        XCTAssertTrue(
            waitUntil { app.staticTexts["Only you see this. Nobody on it is told."].isHittable }, "Who should show")

        // A new sheet in the same place opens at its own height: New promise, swiped up to full height, then "Open it"
        // on the Basketball already on today opens that promise short again.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: sheetTop))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")

        // Words typed in Details save once the keyboard goes, even as the sheet closes: opened again, they're there.
        bubble.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet again")
        sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        let details = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Optional'"))
            .firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5), "Swiping up should show Details")
        details.tap()
        details.typeText("Bring the ball")
        app.buttons["keyboard-strip-hide"].tap()
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")
        sleep(2)
        bubble.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Tapping the bubble should open its sheet again")
        sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Bring the ball'")).firstMatch
                .waitForExistence(timeout: 5), "What was typed in Details should have saved")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")
        let friendsTabs = app.buttons.matching(identifier: "Friends").allElementsBoundByIndex.filter(\.isHittable)
        try XCTUnwrap(friendsTabs.max { $0.frame.minY < $1.frame.minY }, "The Friends tab should show").tap()
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet on What")
        typeTitle(app, "Basketball")
        app.buttons["keyboard-strip-hide"].tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Details"].exists, "New promise should be at full height, Details showing")
        let openIt = app.buttons["Open it"]
        XCTAssertTrue(openIt.waitForExistence(timeout: 5), "New promise should say Basketball is already on today")
        openIt.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Open it should open the promise's sheet")
        sleep(2)
        attachScreenshot(named: "opened-from-new-promise")
        XCTAssertFalse(
            app.staticTexts["Details"].exists, "The promise's sheet should open short, Details below the fold")
    }

    /// Tim, 2026-12-21 (spec F4, "Everyone on a promise"): before its day, a tap on a face on the swiped-up card shows
    /// Remove above it; Remove takes the friend off with Saved · Undo, and Undo puts them back where they were. The only
    /// friend on a promise can't come off, and on the short card a tap does nothing. Break: the menu on the short card or
    /// on the only friend, Remove not taking them off, Undo not bringing them back, or the card moving as they come back.
    @MainActor
    func testTapAFaceToRemoveAndUndo() throws {
        let app = try launchWithJeun()
        try addFriend(app, "Mia")
        _ = try openLunchTomorrow(app)
        let faces = app.otherElements["promise-faces"]
        let jeun = faces.buttons["Jeun"]
        let mia = faces.buttons["Mia"]
        let remove = app.buttons["Remove Jeun"]
        XCTAssertTrue(jeun.waitForExistence(timeout: 5), "Jeun's face should be on the short card")
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Promise · Jeun'")).firstMatch.exists,
            "The top line should have no names")
        swipeUp(app)
        jeun.tap()
        sleep(1)
        XCTAssertFalse(remove.exists, "The only friend on a promise can't come off")
        attachScreenshot(named: "faces-only-friend")

        // Add Mia, then open the card again: short, with both faces, where a tap does nothing.
        faces.buttons["Add a friend"].tap()
        app.otherElements["who-else"].buttons["Mia"].tap()
        XCTAssertTrue(mia.waitForExistence(timeout: 5), "Mia's face should join the row")
        let undo = app.buttons["saved-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "Adding Mia should save, with Undo")
        let title = app.descendants(matching: .any)["title-words"]
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !title.exists }, "Dragging the sheet down should close it")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lunch'")).firstMatch.tap()
        XCTAssertTrue(mia.waitForExistence(timeout: 5), "Both faces should be on the short card")
        sleep(1)
        jeun.tap()
        sleep(1)
        XCTAssertFalse(remove.exists, "The short card's faces shouldn't offer Remove")
        attachScreenshot(named: "faces-short")

        swipeUp(app)
        jeun.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        attachScreenshot(named: "faces-menu")
        remove.tap()
        XCTAssertTrue(waitUntil { !jeun.exists }, "Remove should take Jeun off")
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "Remove should save, with Undo")
        attachScreenshot(named: "faces-removed")
        let bonusLine = app.descendants(matching: .any)["early-keep"]
        let before = bonusLine.frame.minY
        undo.tap()
        XCTAssertTrue(jeun.waitForExistence(timeout: 10), "Undo should put Jeun back")
        sleep(1)
        XCTAssertEqual(bonusLine.frame.minY, before, accuracy: 1, "The bonus line should keep its height")
        XCTAssertLessThan(jeun.frame.minX, mia.frame.minX, "Jeun should be back in the old place, before Mia")
        attachScreenshot(named: "faces-undone")
    }

    /// Tim, 2026-12-25 (spec F4, "Everyone on a promise"): with Remove open, one tap closes it and does what was tapped.
    /// Break: another face, or the time, needing a second tap; or empty space or the same face leaving Remove open.
    @MainActor
    func testATapElsewhereClosesRemoveAndStillCounts() throws {
        let app = try launchWithJeun()
        let faces = try openLunchWithJeunAndMia(app)
        let (jeun, mia) = (faces.buttons["Jeun"], faces.buttons["Mia"])
        let (removeJeun, removeMia) = (app.buttons["Remove Jeun"], app.buttons["Remove Mia"])

        jeun.tap()
        XCTAssertTrue(removeJeun.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        mia.tap()
        XCTAssertTrue(removeMia.waitForExistence(timeout: 5), "One tap on Mia's face should move Remove to Mia")
        XCTAssertFalse(removeJeun.exists, "Jeun's Remove should be gone")
        attachScreenshot(named: "remove-moved-to-mia")

        mia.tap()
        XCTAssertTrue(waitUntil { !removeMia.exists }, "A second tap on the same face should close Remove")

        jeun.tap()
        XCTAssertTrue(removeJeun.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        // Right of the title's top line, where nothing is.
        let title = app.descendants(matching: .any)["title-words"]
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width - 30, dy: title.frame.minY - 14)).tap()
        XCTAssertTrue(waitUntil { !removeJeun.exists }, "A tap on empty space should close Remove")

        jeun.tap()
        XCTAssertTrue(removeJeun.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        app.buttons["Pick a time"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5), "One tap should open the wheel")
        XCTAssertFalse(removeJeun.exists, "Remove should be gone")
        attachScreenshot(named: "remove-gone-time-open")
    }

    /// Lunch tomorrow's whole card, with Mia added: the only friend on a promise has no Remove. Returns the faces.
    @MainActor
    private func openLunchWithJeunAndMia(_ app: XCUIApplication) throws -> XCUIElement {
        try addFriend(app, "Mia")
        _ = try openLunchTomorrow(app)
        let faces = app.otherElements["promise-faces"]
        swipeUp(app)
        faces.buttons["Add a friend"].tap()
        let whoElse = app.otherElements["who-else"]
        whoElse.buttons["Mia"].tap()
        XCTAssertTrue(faces.buttons["Mia"].waitForExistence(timeout: 5), "Mia's face should join the row")
        // "Who else?" stands where the day and time do.
        whoElse.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Pick a time"].waitForExistence(timeout: 5), "Done should show the time again")
        return faces
    }

    /// Remove also closes for what the system draws and for a drag. Breaks if Counts as, the title or a drag up leaves
    /// it hanging over the card (Tim, 2026-12-25: "it should just go away when you tap anywhere else").
    @MainActor
    func testCountsAsTheTitleAndADragCloseRemove() throws {
        let app = try launchWithJeun()
        let jeun = try openLunchWithJeunAndMia(app).buttons["Jeun"]
        let remove = app.buttons["Remove Jeun"]
        let title = app.descendants(matching: .any)["title-words"]
        let atTop = title.frame

        jeun.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        app.buttons["Counts as Meet up"].tap()
        XCTAssertTrue(app.buttons["Give · 40 stars"].waitForExistence(timeout: 5), "One tap should open Counts as")
        app.buttons["Give · 40 stars"].tap()
        XCTAssertTrue(app.buttons["Counts as Give"].waitForExistence(timeout: 5), "It should count as Give")
        XCTAssertTrue(waitUntil { !remove.exists }, "Counts as should close Remove")

        if !remove.exists { jeun.tap() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        app.staticTexts["Details"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        XCTAssertTrue(waitUntil { !remove.exists }, "A drag should close Remove")
        attachScreenshot(named: "remove-gone-after-drag")

        // The same face, with a finger that slides a little and slowly before it lifts, sideways and down.
        for slide in [CGVector(dx: 14, dy: 0), CGVector(dx: 0, dy: 14)] {
            if !remove.exists { jeun.tap() }
            XCTAssertTrue(remove.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
            let face = jeun.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3))
            face.press(
                forDuration: 0.2, thenDragTo: face.withOffset(slide), withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
            XCTAssertFalse(remove.exists, "A second tap that slid by \(slide) should close Remove, not open it again")
        }

        // The drag left the title scrolled out of sight, with Remove over its place: back to the top, where it can be seen.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
        XCTAssertTrue(waitUntil { title.frame == atTop }, "A drag down should bring the title back")
        if !remove.exists { jeun.tap() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "A tap on Jeun's face should show Remove")
        title.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["sheet-title-field"].waitForExistence(timeout: 5),
            "One tap on the title should edit it")
        XCTAssertTrue(waitUntil { !remove.exists }, "The title should close Remove")
        attachScreenshot(named: "remove-gone-title")
    }

    /// Tim, 2026-12-23 (spec F4, "Everyone on a promise"): ＋ Add shows "Who else?" over the day, time and counts as, and
    /// nothing moves: the closest four, then More with everyone, ticked if they're on it. Break: the card moving as Add
    /// opens or a friend joins, a tap on a face not putting them on, More's Done losing a pick, the list left
    /// squeezed after a drag down, or the card tall or moved after it.
    @MainActor
    func testAddFromWhoElseAndMore() throws {
        let app = try launchWithJeun()
        let names = ["Mia", "Noah", "Leo", "Priya", "Ava", "Zoe"]
        for name in names { try addFriend(app, name) }
        _ = try openLunchTomorrow(app)
        let faces = app.otherElements["promise-faces"]
        let whoElse = app.otherElements["who-else"]
        let places = { [app.descendants(matching: .any)["title-words"].frame, app.buttons["Call it off"].frame] }
        let before = places()
        let day = app.buttons["promise-day"].frame
        // This card can fill the screen by itself, and then Details waits under the buttons from the start.
        let details = app.staticTexts["Details"].exists
        faces.buttons["Add a friend"].tap()
        XCTAssertTrue(whoElse.buttons["2 more friends"].waitForExistence(timeout: 5), "Four of six, then More")
        sleep(1)
        XCTAssertEqual(places(), before, "Who else? shouldn't move the card")
        attachScreenshot(named: "who-else")
        let next = try XCTUnwrap(names.first { whoElse.buttons[$0].exists })
        whoElse.buttons[next].tap()
        XCTAssertTrue(faces.buttons[next].waitForExistence(timeout: 5), "One tap should put \(next) on")
        sleep(1)
        XCTAssertEqual(places(), before, "The card shouldn't move as \(next) joins")

        let hidden = try XCTUnwrap(names.first { $0 != next && !whoElse.buttons[$0].exists })
        whoElse.buttons["1 more friend"].tap()
        XCTAssertTrue(app.buttons["Done · 2 of 5"].waitForExistence(timeout: 5), "More should tick who's on it")
        // Dragged down to the short card's height, the list goes back up.
        sleep(1)
        let listTop = app.buttons["sheet-back"].frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: listTop.minY - 10))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        sleep(2)
        XCTAssertEqual(app.buttons["sheet-back"].frame, listTop, "The list should stay at full height")
        app.buttons[hidden].tap()
        attachScreenshot(named: "who-else-more")
        app.buttons["Done · 3 of 5"].tap()
        XCTAssertTrue(faces.buttons[hidden].waitForExistence(timeout: 5), "\(hidden) should join the row")
        XCTAssertFalse(whoElse.exists, "Done in More should bring the day, time and counts as back")
        sleep(1)
        XCTAssertEqual(
            app.staticTexts["Details"].exists, details, "The card should be as short as it opened, Details too")
        XCTAssertEqual(places(), before, "The card should be back where it was")

        faces.buttons["Add a friend"].tap()
        XCTAssertTrue(whoElse.buttons["Done"].waitForExistence(timeout: 5), "Add should show Who else? again")
        XCTAssertFalse(whoElse.buttons["1 more friend"].exists, "With four others there is no More")
        for name in names.filter({ !faces.buttons[$0].exists }).prefix(2) { whoElse.buttons[name].tap() }
        XCTAssertTrue(waitUntil { !faces.buttons["Add a friend"].isEnabled }, "With five on it, Add should be off")
        // Move is tapped by its place, with no wait, so the tap can land while "Who else?" is still fading out over it.
        whoElse.buttons["Done"].tap()
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: day.maxX - 30, dy: day.midY)).tap()
        let back = app.buttons["sheet-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Move tapped right after Done should open the Day page")
        back.tap()
        XCTAssertTrue(app.buttons["promise-day"].waitForExistence(timeout: 5), "Back should show the card's rows")
        XCTAssertFalse(whoElse.exists, "Done should bring the day, time and counts as back")
        attachScreenshot(named: "who-else-done")
    }

    /// Code review, 2026-12-16: once a move saves in place the sheet goes by the new day. Break: a promise moved to
    /// today keeping its day row open and offering Call it off, which is only for before its day.
    @MainActor
    func testAPromiseMovedToTodayGoesByItsNewDay() throws {
        let app = try launchWithJeun()
        let day = try openLunchTomorrow(app)
        XCTAssertTrue(app.buttons["Call it off"].exists, "Before its day it's Call it off")
        day.tap()
        let todayCell = calendarDay(app, .now)
        XCTAssertTrue(todayCell.waitForExistence(timeout: 5), "The Day page should show today")
        todayCell.tap()
        // Today locks it (specs/013-edit-in-place, "Moving the day"): said first, then moved by the button.
        app.buttons["Move to today"].tap()
        XCTAssertTrue(app.buttons["saved-undo"].waitForExistence(timeout: 10), "The move should save by itself")
        attachScreenshot(named: "moved-to-today")
        XCTAssertEqual(day.value as? String, "Locked on its day")
        XCTAssertTrue(app.buttons["I can't make it"].exists, "On its day it's I can't make it")
        XCTAssertFalse(app.buttons["Call it off"].exists, "Call it off is only for before its day")
    }

    /// Tim, 2026-12-16 (specs/013-edit-in-place, "Moving the day"): a day that ends the Kept your word bonus says so and
    /// saves nothing until its button is tapped; Back leaves the day as it was; moving back brings the bonus back, and
    /// waits for its button too. Break: a tapped day saving before its button, or Back keeping the day tapped.
    @MainActor
    func testADayWithACostWaitsForItsButton() throws {
        let app = try launchWithJeun()
        let day = try openLunchTomorrow(app)
        let before = day.label
        let later = Calendar.current.date(byAdding: .day, value: 3, to: .now) ?? .now
        // Tim, 2026-12-16: the bonus is only for its day, and the sheet says so before. Break: no line, or one that
        // asks first.
        let early = app.descendants(matching: .any)["early-keep"]
        XCTAssertTrue(early.exists, "Before its day the sheet should say doing it now ends the bonus")
        XCTAssertTrue(early.label.contains("Doing it today ends the Kept your word bonus"), early.label)
        attachScreenshot(named: "early-keep")

        day.tap()
        var laterDay = calendarDay(app, later)
        XCTAssertTrue(laterDay.waitForExistence(timeout: 5), "The Day page should show the days ahead")
        sleep(1)
        attachScreenshot(named: "day-page")
        laterDay.tap()
        let cost = app.descendants(matching: .any)["move-cost"]
        XCTAssertTrue(cost.waitForExistence(timeout: 5), "A day that ends the bonus should say so")
        XCTAssertTrue(cost.label.contains("ends the Kept your word bonus"), "It should name the bonus: \(cost.label)")
        attachScreenshot(named: "day-page-bonus")
        // Well past edit in place's half second: nothing saved.
        sleep(2)
        XCTAssertFalse(app.buttons["saved-undo"].exists, "Nothing should save before the button")
        app.buttons["sheet-back"].tap()
        XCTAssertTrue(day.waitForExistence(timeout: 5), "Back should go back to the promise")
        sleep(1)
        XCTAssertEqual(day.label, before, "Back should leave the day as it was")
        XCTAssertFalse(app.buttons["saved-undo"].exists, "Back should save nothing")

        day.tap()
        laterDay = calendarDay(app, later)
        XCTAssertTrue(laterDay.waitForExistence(timeout: 5), "The Day page should open again")
        laterDay.tap()
        let move = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move to '")).firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5), "The day should wait for its button")
        move.tap()
        XCTAssertTrue(app.buttons["saved-undo"].waitForExistence(timeout: 10), "The button should move it, saved")
        XCTAssertNotEqual(day.label, before, "The day row should say the new day")
        attachScreenshot(named: "moved-with-the-button")

        // Tim, 2026-12-16: back on its first day the bonus is back. Moving back costs nothing but still waits for its
        // button ("when I click on a different date, it just automatically confirms, and that's not something that I
        // want to do"); then the later day warns again. Break: a tap on a day with no cost moving it, or the bonus
        // staying gone.
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        sleep(7)
        day.tap()
        let firstDay = calendarDay(app, tomorrow)
        XCTAssertTrue(firstDay.waitForExistence(timeout: 5), "The Day page should open again")
        firstDay.tap()
        XCTAssertTrue(move.waitForExistence(timeout: 5), "A day with no cost should wait for its button too")
        XCTAssertFalse(cost.exists, "Moving back to its first day costs nothing")
        sleep(2)
        XCTAssertTrue(app.buttons["sheet-back"].exists, "A tapped day shouldn't leave the Day page")
        XCTAssertFalse(app.buttons["saved-undo"].exists, "A tapped day shouldn't save anything")
        attachScreenshot(named: "day-move-back")
        move.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { day.label == before }, "Its button should move it back")
        XCTAssertTrue(app.buttons["saved-undo"].waitForExistence(timeout: 10), "The move back should save")
        sleep(2)
        day.tap()
        laterDay = calendarDay(app, later)
        XCTAssertTrue(laterDay.waitForExistence(timeout: 5), "The Day page should open again")
        laterDay.tap()
        XCTAssertTrue(cost.waitForExistence(timeout: 5), "Back on its first day, moving away should warn again")
        attachScreenshot(named: "bonus-back")
    }

    /// A day in the Day page's calendar, turning the month when it's in another one: the page opens on the month of the
    /// promise's day, so near a month's end the day asked for can be in the next or the one before.
    @MainActor
    private func calendarDay(_ app: XCUIApplication, _ date: Date) -> XCUIElement {
        let cell = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", Self.long(date))).firstMatch
        if cell.waitForExistence(timeout: 3) { return cell }
        app.buttons["Next month"].tap()
        if cell.waitForExistence(timeout: 2) { return cell }
        app.buttons["Previous month"].tap()
        app.buttons["Previous month"].tap()
        return cell
    }

    /// "Wednesday, December 16", as the calendar's days start their labels.
    private static func long(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.wide).day().locale(Locale(identifier: "en_US")))
    }

    /// Friends → Jeun → Make a promise, "Lunch" tomorrow (so its bonus is on offer); then Today → tomorrow on the strip
    /// → Lunch. Answers its day row.
    @MainActor
    private func openLunchTomorrow(_ app: XCUIApplication) throws -> XCUIElement {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        app.buttons["Jeun"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let what = app.descendants(matching: .any)["title-words"]
        let field = app.descendants(matching: .any)["sheet-title-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet on What")
        app.buttons["promise-day"].tap()
        let tomorrowCell = calendarDay(app, tomorrow)
        XCTAssertTrue(tomorrowCell.waitForExistence(timeout: 5), "The Day page should show tomorrow")
        // A tap only shows the day; Choose picks it and slides back (Tim, 2026-12-16). Break: the tap picking it.
        tomorrowCell.tap()
        let choose = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose '")).firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "A tapped day should wait for Choose")
        sleep(1)
        XCTAssertTrue(app.buttons["sheet-back"].exists, "A tapped day shouldn't leave the Day page")
        attachScreenshot(named: "day-choose")
        choose.tap()
        XCTAssertTrue(waitUntil { what.exists || field.exists }, "Choose should go back to New promise")
        sleep(1)
        // Return in What goes on to Day (spec 014), so the keyboard is put away with the strip's button.
        typeTitle(app, "Lunch")
        app.buttons["keyboard-strip-hide"].tap()
        app.buttons["Promise it"].tap()
        XCTAssertTrue(waitUntil { !app.buttons["Promise it"].exists }, "Promise it should make it and close")

        let tabs = app.buttons.matching(identifier: "Today").allElementsBoundByIndex
        try XCTUnwrap(tabs.max { $0.frame.minY < $1.frame.minY }, "The Today tab should show").tap()
        let short = tomorrow.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "en_US")))
        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(short), ")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "The strip should show tomorrow")
        tile.tap()
        sleep(2)
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lunch'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "Lunch should be on tomorrow")
        bubble.tap()
        let day = app.buttons["promise-day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5), "Tapping Lunch should open its sheet")
        sleep(1)
        return day
    }

    /// Swipes the open card up from its short height, to show Details.
    @MainActor
    private func swipeUp(_ app: XCUIApplication) {
        let title = app.descendants(matching: .any)["title-words"]
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: title.frame.minY - 50))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        XCTAssertTrue(app.staticTexts["Details"].waitForExistence(timeout: 5), "Swiping up should show Details")
        sleep(1)
    }

    /// Types in New promise's title: tapped first unless the keyboard is already on it (spec 014 puts it there).
    @MainActor
    private func typeTitle(_ app: XCUIApplication, _ text: String) {
        let field = app.descendants(matching: .any)["sheet-title-field"]
        if !field.exists { app.descendants(matching: .any)["title-words"].tap() }
        field.typeText(text)
    }

    private func waitUntil(timeout: TimeInterval = 5, _ done: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !done() && Date.now < deadline { usleep(200_000) }
        return done()
    }

    @MainActor
    private func launchWithJeun() throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        try addFriend(app, "Jeun")
        return app
    }

    /// Adds a close friend from the empty Today or from Friends.
    @MainActor
    private func addFriend(_ app: XCUIApplication, _ name: String) throws {
        // The Add a friend on screen (another can sit off it, behind the frame).
        let addFriend = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = addFriend.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        try XCTUnwrap(onScreen, "Add a friend should be on screen, for \(name)").tap()
        app.textFields["First name"].typeText("\(name)\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add \(name)"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10), "\(name) should be in the list")
    }

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
