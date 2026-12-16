import XCTest
import ObjectiveC

/// Tim's recording (2026-12-16): with the streak panel open over Today, he taps "Night" under "Streak goes up". It shows
/// selected, and a quarter of a second later it is back on "Glass + night". One tap, then watch for a second.
final class PickStays: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        Self.skipIdleWait()
        app = XCUIApplication()
        app.launch()
    }

    /// The prototype never goes idle, and XCTest waits for idle before every tap. Without this every step waits forever.
    private static func skipIdleWait() {
        guard let cls = NSClassFromString("XCUIApplicationProcess") else { return }
        let one: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let two: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        if let m = class_getInstanceMethod(cls, NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:")) {
            method_setImplementation(m, imp_implementationWithBlock(one))
        }
        if let m = class_getInstanceMethod(cls, NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")) {
            method_setImplementation(m, imp_implementationWithBlock(two))
        }
    }

    /// Opens a panel from the drawer and pulls it up to full height.
    private func open(_ panel: String) {
        let row = app.buttons[panel].firstMatch
        for _ in 0..<3 where !row.exists {
            let menu = app.buttons["Menu"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 20), "the menu")
            menu.tap()
            _ = row.waitForExistence(timeout: 3)
        }
        row.tap()
        XCTAssertTrue(app.collectionViews["panel"].waitForExistence(timeout: 5), "\(panel) opened")
        Thread.sleep(forTimeInterval: 1)
        // Pull it up to full height by its title bar, as in Tim's recording.
        let bar = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        bar.press(forDuration: 0.1, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: -500)))
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Scrolls the panel until `element` is on screen.
    private func reveal(_ element: XCUIElement) {
        let panel = app.collectionViews["panel"]
        for _ in 0..<30 where !(element.exists && element.isHittable) {
            panel.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(element.isHittable, "\(element) on screen")
    }

    /// Taps `segment` once, then checks for a second that it stays picked and, if given, that the words under it follow.
    private func tapStays(_ segment: XCUIElement, note: String? = nil) {
        reveal(segment)
        segment.tap()
        let start = Date()
        var seen: [Bool] = []
        while Date().timeIntervalSince(start) < 1.2 { seen.append(segment.isSelected) }
        XCTAssertTrue(seen.last == true, "\(segment.label): stayed picked a second later \(seen)")
        if let note { XCTAssertTrue(app.staticTexts[note].exists, "\(segment.label): the words under it say \"\(note)\"") }
    }

    /// On the simulator a tap sometimes lands between two of Today's redraws and sticks even with the bug, so each test
    /// flips between two options 4 times: with the bug, at least one of the 8 taps jumps back.
    private func flip(_ a: XCUIElement, _ aNote: String? = nil, _ b: XCUIElement, _ bNote: String? = nil) {
        for _ in 0..<4 {
            tapStays(a, note: aNote)
            tapStays(b, note: bNote)
        }
    }

    func testStreakGoesUpPickStays() {
        open("Streak moments")
        let picker = app.segmentedControls.containing(.button, identifier: "Glass")
        flip(picker.buttons["Night"], "A dark sky with embers; a milestone floods the screen with the new colour.",
             picker.buttons["Glass"], "Today dims under frosted glass; the flame grows in one of Today's bubbles.")
    }

    func testLinePickStays() {
        open("Streak moments")
        flip(app.segmentedControls.buttons["General"], nil, app.segmentedControls.buttons["About what you did"], nil)
    }

    func testSettingsPickStays() {
        open("Settings")
        flip(app.segmentedControls.buttons["Grows"], nil, app.segmentedControls.buttons["Jumps up"], nil)
    }
}
