import XCTest

/// Show up now · Text through the real app, run by hand with the "Nudge Journeys" scheme against `pnpm dev`, like
/// FriendsJourneyTests. Without an AI key `pnpm dev` writes no first draft, so the bubble opens empty to write in.
final class TextDraftJourneyTests: XCTestCase {
    /// Show up now on a Text promise opens its draft and Messages. Break: the draft part not starting (2026-12-15: its
    /// `.task` sat on an empty Group, so it never ran, and Text showed only "You wrote", with no way to send).
    @MainActor
    func testShowUpNowOpensTheTextDraft() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-appearance", "light"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        try addNoah(app)

        // Friends → Noah → Make a promise, counted as Text, for today.
        app.buttons["Noah"].press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let what = app.descendants(matching: .any)["title-words"]
        putAwayOpeningKeyboard(app)
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        what.tap()
        app.descendants(matching: .any)["sheet-title-field"].typeText("Wish him luck before Thursday")
        app.buttons["keyboard-strip-hide"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Counts as'")).firstMatch.tap()
        app.buttons["Text · 10 stars"].firstMatch.tap()
        app.buttons["Promise it"].tap()
        // The tab is found once the sheet has gone: found while it closes, the Today buttons change under the tap.
        XCTAssertTrue(app.buttons["Promise it"].waitForNonExistence(timeout: 10), "Promise it should make it and close")

        // Today (the tab bar's) → the promise → Show up now.
        let todayTab = app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex.last
        try XCTUnwrap(todayTab, "The tab bar should have Today").tap()
        let bubble = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Wish him luck'")).firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 10), "The promise should be on Today")
        bubble.tap()
        let showUp = app.buttons["Show up now"]
        XCTAssertTrue(showUp.waitForExistence(timeout: 5), "The promise's sheet should have Show up now")
        showUp.tap()
        // Before Allow, a Text draft asks first with the chat's consent sheet (spec 010, decision 8; #512). Break: the
        // draft asked for with no consent, or Allow not going back to the draft.
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "Text should ask with the consent sheet before Allow")
        allow.tap()

        XCTAssertTrue(
            app.staticTexts["Your text to Noah · tap to edit"].waitForExistence(timeout: 10),
            "Text should open the draft for Noah")
        XCTAssertTrue(app.buttons["Open Messages with the draft"].exists, "Text should offer Messages")

        // Break: a new draft each time the sheet opens, so coming back from Messages loses your words.
        let words = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "label == 'Your text to Noah · tap to edit' AND (elementType == %d OR elementType == %d)",
                XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue)
        ).firstMatch
        XCTAssertTrue(waitUntil { words.isEnabled }, "The draft should be editable once Nudge is done")
        words.tap()
        words.typeText(" See you!")
        app.buttons["keyboard-strip-hide"].tap()
        let grabber = app.buttons["Sheet Grabber"].firstMatch.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grabber.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(waitUntil { !showUp.exists && !words.exists }, "Dragging down should close the sheet")
        bubble.tap()
        XCTAssertTrue(showUp.waitForExistence(timeout: 5), "The promise's sheet should open again")
        showUp.tap()
        XCTAssertTrue(words.waitForExistence(timeout: 10), "Text should open the draft again")
        XCTAssertTrue(
            (words.value as? String ?? "").contains("See you!"),
            "Your words should still be there, got \(words.value ?? "")")
    }

    /// Waits up to 10 seconds for `condition`.
    @MainActor
    private func waitUntil(_ condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(10)
        while !condition() && Date.now < deadline { usleep(200_000) }
        return condition()
    }

    /// Adds Noah from the empty Today's Add a friend (the one on screen; the hidden Friends tab has its own).
    @MainActor
    private func addNoah(_ app: XCUIApplication) throws {
        let buttons = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = buttons.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        try XCTUnwrap(onScreen, "Should land on Today, with Add a friend").tap()
        app.textFields["First name"].typeText("Noah\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Noah"].tap()
        XCTAssertTrue(app.buttons["Noah"].waitForExistence(timeout: 10), "Noah should be in the list")
    }

    /// New promise opens with the keyboard on What when a friend is already on it (spec 014, point 7). This puts it
    /// away with the strip's button, so the test starts from the sheet at rest.
    @MainActor
    private func putAwayOpeningKeyboard(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "New promise should open with the keyboard on What")
        app.buttons["keyboard-strip-hide"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "The strip's button should put the keyboard away")
    }
}
