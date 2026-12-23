import XCTest

/// The light open and the rising sheet (spec 010, "The chat feels like an agent"). Run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev` with an AI key (or a stand-in for it): it waits for Nudge's answers.
final class ChatLightOpenJourneyTests: XCTestCase {
    /// The bar opens only the box with 3 suggestions over it; a suggestion fills the box and sends nothing. The box
    /// takes a short message, a long one that wraps, Return and pasted words near the 2,000 limit with the keyboard up
    /// and nothing closing. Sending raises the chat; the second exchange shows alone with Earlier over it, which shows
    /// the first again. Within the hour the bar opens the whole chat. Break: the chat opening with the box, a
    /// suggestion sending, the box closing or the keyboard going while typing, or the newest exchange below older ones.
    @MainActor
    func testTheLightOpenThenTheRisingSheet() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")

        bar.tap()
        let suggestions = app.buttons.matching(identifier: "suggestion")
        XCTAssertTrue(suggestions.firstMatch.waitForExistence(timeout: 5), "The box should open with suggestions")
        XCTAssertEqual(suggestions.count, 3, "Three suggestions")
        XCTAssertFalse(app.buttons["Done"].exists, "No chat until you send")
        let first = suggestions.firstMatch.label
        suggestions.firstMatch.tap()
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        XCTAssertEqual(box.value as? String, first, "A suggestion fills the box")
        XCTAssertFalse(app.buttons["Done"].waitForExistence(timeout: 1), "A suggestion doesn't send")
        attachScreenshot(named: "light-open-suggestion")

        // Short, then long enough to wrap to 3 lines, then Return: the box grows, the keyboard stays.
        clear(box, in: app)
        app.typeText("Lunch with Sam")
        let oneLine = box.frame.height
        app.typeText(
            " on Sunday at the new place on 24th, and remind me the day before to book a table for four people")
        let grown = Date.now.addingTimeInterval(2)
        while box.frame.height < oneLine + 20 && Date.now < grown { usleep(100_000) }
        XCTAssertGreaterThan(box.frame.height, oneLine + 20, "Long words should wrap to more lines")
        app.keyboards.buttons["Return"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard should stay up")
        XCTAssertFalse(app.buttons["Done"].exists, "Return doesn't send")
        XCTAssertFalse(suggestions.firstMatch.exists, "A suggestion could replace your words")
        attachScreenshot(named: "light-open-long")

        // Pasted words near the limit: they all go in and the box stays open at its tallest.
        clear(box, in: app)
        UIPasteboard.general.string = String(
            String(repeating: "Dinner with Noah on Friday at seven. ", count: 60).prefix(1990))
        box.press(forDuration: 1.0)
        let paste = app.menuItems["Paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "Paste should show")
        paste.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "The keyboard should stay up after paste")
        XCTAssertEqual((box.value as? String)?.count, 1990, "All the pasted words should go in")
        XCTAssertTrue(app.buttons["Send"].firstMatch.isHittable, "Send should stay in sight")
        attachScreenshot(named: "light-open-pasted")

        clear(box, in: app)
        app.typeText("Noah's leaving for Indonesia in March, we should do something before")
        app.buttons["Send"].firstMatch.tap()
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The first send asks for the OK")
        allow.tap()
        let reply = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "That's a big move")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 15), "Nudge's reply should show")
        XCTAssertFalse(app.buttons["Earlier"].exists, "Nothing earlier on the first exchange")
        let mine = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Noah's leaving")).firstMatch
        XCTAssertLessThan(mine.frame.minY, app.frame.height * 0.3, "The exchange starts at the top")
        attachScreenshot(named: "sheet-first-exchange")

        // The OK put the keyboard away; the chat's box takes it back.
        let chatBox = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Tell Nudge anything…"))
            .firstMatch
        chatBox.tap()
        app.typeText("It's been a busy week, what should I do")
        app.buttons["Send"].firstMatch.tap()
        let second = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "That sounds like a lot"))
            .firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 15), "The second reply should show")
        let earlier = app.buttons["Earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 3), "Earlier should sit over the newest exchange")
        XCTAssertFalse(reply.isHittable, "The first exchange should be out of sight")
        XCTAssertFalse(app.buttons["1 new, go to the newest"].exists, "The reply on screen isn't counted as new")
        attachScreenshot(named: "sheet-second-exchange")
        earlier.tap()
        XCTAssertTrue(reply.waitForHittable(timeout: 3), "Earlier should show the first exchange")
        attachScreenshot(named: "sheet-earlier")

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 5), "Done closes the chat")
        XCTAssertTrue(bar.waitForExistence(timeout: 3), "The bar should be back, with no box left open")
        bar.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "Within the hour the bar opens the whole chat")
        XCTAssertTrue(second.waitForExistence(timeout: 3), "Where you left off")
        if !app.keyboards.firstMatch.exists { chatBox.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "The keyboard should be up")
        XCTAssertTrue(second.waitForHittable(timeout: 3), "The newest exchange stays with the keyboard up")
        XCTAssertFalse(reply.isHittable, "The keyboard should not bring the first exchange back")
        attachScreenshot(named: "sheet-keyboard-again")
    }

    /// Three taps select a paragraph, and the on-screen key deletes it: a typed delete would hide the keyboard. Again
    /// until the box is empty, as line breaks part the words into more paragraphs.
    @MainActor
    private func clear(_ box: XCUIElement, in app: XCUIApplication) {
        func words() -> String {
            let value = box.value as? String ?? ""
            return value == box.placeholderValue ? "" : value
        }
        let delete = app.keyboards.keys["delete"].firstMatch
        for _ in 0..<8 where !words().isEmpty {
            box.tap(withNumberOfTaps: 3, numberOfTouches: 1)
            delete.tap()
            guard !words().isEmpty else { break }
            // A line break left on its own can't be selected: from the end, delete takes it.
            box.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
            delete.tap()
        }
        XCTAssertEqual(words(), "", "The box should be empty")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIElement {
    fileprivate func waitForHittable(timeout: TimeInterval) -> Bool {
        let end = Date.now.addingTimeInterval(timeout)
        while Date.now < end {
            if exists && isHittable { return true }
            usleep(100_000)
        }
        return false
    }
}
