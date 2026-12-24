import XCTest

/// Dragging the keyboard away from the chat (spec 010, "Dragging the keyboard away"). Run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like the other journeys. The chat comes from `-sample-chat`, so it needs no AI.
final class ChatKeyboardJourneyTests: XCTestCase {
    /// Tim, 2026-12-23, from a recording on an iPhone: "Glitch when closing keyboard". With "hi" in the
    /// box, a drag up and one of a few points keep the keyboard. A slow drag down that starts on the card, held halfway
    /// down the keyboard, has it gone and the box at the bottom while the finger still holds. Break: the keyboard still
    /// up under the finger, to drop in one frame as it's let go; the chat staying behind the finger or the box; the box
    /// moving after; "hi" lost.
    @MainActor
    func testADragDownPutsTheKeyboardAwayAndTheWordsFollow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "The chat should open with the keyboard")
        Thread.sleep(forTimeInterval: 1)

        // Not by its placeholder, which goes once there are words in the box.
        let box = app.textFields.firstMatch
        for key in ["h", "i"] {
            let small = keyboard.keys[key]
            (small.exists ? small : keyboard.keys[key.uppercased()]).tap()
        }
        let typed = box.value as? String
        XCTAssertEqual(typed?.lowercased(), "hi", "The box should take the words")

        let row = app.buttons["Add details"].firstMatch
        let up = keyboard.frame
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: up.midX, dy: row.frame.midY))
        for (move, what) in [(-60.0, "up"), (16, "of a few points")] {
            start.press(
                forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: move)), withVelocity: 150,
                thenHoldForDuration: 0.5)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(keyboard.exists, "A drag \(what) should keep the keyboard")
        }

        let before = (box: box.frame.maxY, row: row.frame.minY)
        let far = up.midY - start.screenPoint.y
        let drag = Watch(every: 0.2) { (keyboard: keyboard.exists, box: box.frame.maxY, row: row.frame.minY) }
        start.press(
            forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: far)), withVelocity: 150,
            thenHoldForDuration: 2)
        drag.stop()
        // The first look with the row at rest: the finger has stopped, and holds for two more seconds.
        let atRest = zip(drag.seen, drag.seen.dropFirst()).first {
            abs($0.row - before.row) > 20 && abs($0.row - $1.row) < 1
        }
        let held = try XCTUnwrap(atRest?.1, "The drag should be watched")
        XCTAssertFalse(held.keyboard, "The keyboard should be gone while the finger still holds")
        XCTAssertGreaterThan(held.box, up.midY, "The box should be down where the keyboard was")
        // At its end the chat comes down with the box, too. A finger moves about 10 points before iOS calls it a drag.
        XCTAssertEqual(
            held.row - before.row, far + held.box - before.box, accuracy: 14,
            "The chat should follow the finger and the box")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(box.frame.maxY, held.box, accuracy: 1, "Nothing should move once it's let go")
        XCTAssertEqual(box.value as? String, typed, "What you typed should stay in the box")
    }

    /// What `read` gives every `seconds`, also while the test is busy holding a finger down.
    @MainActor
    private final class Watch<Seen> {
        private(set) var seen: [Seen] = []
        private var timer: Timer?

        init(every seconds: TimeInterval, _ read: @escaping @MainActor () -> Seen) {
            let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.seen.append(read()) }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func stop() { timer?.invalidate() }
    }
}
