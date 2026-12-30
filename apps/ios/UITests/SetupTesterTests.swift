import XCTest

/// Taps through each setup in the tester, from the light to Done. Red when one of them can't be finished.
final class SetupTesterTests: XCTestCase {
    @MainActor func testBoth() { finish("Night into clean sky", hello: "Hi, Nudge") }
    @MainActor func testTray() { finish("Painting with a tray") }
    @MainActor func testMorning() { finish("Night into morning") }
    @MainActor func testModern() { finish("Clean sky") }

    @MainActor private func finish(_ look: String, hello: String = "Maybe I was") {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-setups"]
        app.launch()
        func tap(_ words: String) {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 30), words)
            button.tap()
            Thread.sleep(forTimeInterval: 1.2)
        }
        tap(look)
        // The painted opening asks for the light twice: far away, then over Earth.
        let hint = app.staticTexts["Tap the light"]
        for _ in 0..<(look.contains("lean sky") ? 1 : 2) {
            XCTAssertTrue(hint.waitForExistence(timeout: 30))
            tap("The light")
            XCTAssertTrue(hint.waitForNonExistence(timeout: 5))
        }
        tap(hello)
        tap("Know what to say")
        tap("Next")
        tap("Type a name")
        app.textFields["First name"].typeText("Leo\n")
        Thread.sleep(forTimeInterval: 1.5)
        let box = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields["Start anywhere"]
        box.tap()
        box.typeText(
            "Walked past that noodle place we used to go to after work and it's still open. Do you remember the soup?")
        Thread.sleep(forTimeInterval: 1.5)
        tap("Text Leo")
        tap("Get closer")
        tap("Next")
        tap("Every 2 weeks")
        tap("Next")
        XCTAssertTrue(app.staticTexts["Go live your day."].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        tap("Done")
        XCTAssertTrue(app.staticTexts["Try a setup"].waitForExistence(timeout: 5))
    }
}
