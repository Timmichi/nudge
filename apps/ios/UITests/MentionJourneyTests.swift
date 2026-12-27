import XCTest

/// Picking a friend with @ (specs/015-notes, "Picking a friend with @"), run by hand with the "Nudge Journeys" scheme
/// against `pnpm dev`, like SignInJourneyTests. The server has no AI key, so Nudge can't answer and the chat puts your words
/// back in its box.
final class MentionJourneyTests: XCTestCase {
    /// @ in Today's box lists your friends; "sa" leaves the two Sams, with last names; a tap puts Sam Lee's name in the
    /// box, and the message in the chat says it. The words that come back still have him picked, and the same works in the
    /// chat's own box. Break: no list, a list the tap goes through, the letters after the @ left behind, the pick lost when
    /// the words come back, or the keyboard going down.
    @MainActor
    func testPickingAFriendInBothBoxes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        for (first, last) in [("Sam", "Lee"), ("Sam", "Ortiz"), ("Noah", "Park"), ("Priya", "Shah"), ("Maya", "Cole")] {
            addFriend(first, last, app)
        }
        app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 10))

        bar.tap()
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        pick(typed: "Dinner with ", box, app, named: "today")
        app.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Allow"].waitForExistence(timeout: 10), "The first send asks for the OK")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Dinner with Sam Lee'")).firstMatch.exists)
        app.buttons["Allow"].tap()

        // Today's box, under the chat, still has the space after the name.
        let chatBox = app.textFields.matching(NSPredicate(format: "value == 'Dinner with Sam Lee'")).firstMatch
        XCTAssertTrue(chatBox.waitForExistence(timeout: 10), "The words come back when Nudge can't answer")
        // Right of the words: the cursor goes after them.
        chatBox.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.25)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.keyboards.keys["delete"].firstMatch.tap()
        XCTAssertEqual(box.value as? String, "Dinner with ", "The name that came back is still picked")
        pick(typed: "", after: "Dinner with ", box, app, named: "chat")
        app.keyboards.keys["delete"].firstMatch.tap()
        app.keyboards.keys["delete"].firstMatch.tap()
        XCTAssertEqual(box.value as? String, "Dinner with ", "Backspace takes the whole name")
    }

    @MainActor
    private func pick(
        typed words: String, after before: String = "", _ box: XCUIElement, _ app: XCUIApplication, named name: String
    ) {
        app.typeText(words + "@")
        let list = app.descendants(matching: .any)["Friends"].firstMatch
        XCTAssertTrue(app.buttons["Sam Lee"].waitForExistence(timeout: 3), "@ should list your friends")
        XCTAssertTrue(app.buttons["Sam Ortiz"].exists)
        XCTAssertTrue(list.exists)
        attachScreenshot(named: "\(name)-1-all")
        app.typeText("sa")
        XCTAssertTrue(app.buttons["Noah"].waitForNonExistence(timeout: 3), "Only the Sams match")
        attachScreenshot(named: "\(name)-2-sa")
        app.buttons["Sam Lee"].tap()
        XCTAssertTrue(app.buttons["Sam Ortiz"].waitForNonExistence(timeout: 3), "The list closes")
        XCTAssertEqual(box.value as? String, before + words + "Sam Lee ")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard stays up")
        attachScreenshot(named: "\(name)-3-picked")
    }

    @MainActor
    private func addFriend(_ first: String, _ last: String, _ app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        let deadline = Date.now.addingTimeInterval(20)
        var onScreen: XCUIElement?
        while onScreen == nil && Date.now < deadline {
            onScreen = buttons.allElementsBoundByIndex.first { $0.isHittable }
            if onScreen == nil { sleep(1) }
        }
        XCTAssertNotNil(onScreen, "Should show Add a friend")
        onScreen?.tap()
        let name = app.textFields["First name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText(first)
        app.textFields["Optional"].tap()
        // The keyboard covers the sheet's Next; its own "next" key does the same.
        app.textFields["Optional"].typeText(last + "\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add \(first)"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 10), "\(first) should be added")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
