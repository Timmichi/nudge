import XCTest
import ObjectiveC

/// Every switch in the prototype's panels keeps the value you picked: flipped quickly, after the panel closes and
/// opens again, and after the app goes to the background (Tim, 2026-12-16: picks kept snapping back).
final class PanelSwitchesStay: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        Self.skipIdleWait()
        app = XCUIApplication()
        app.launch()
    }

    /// The prototype never goes idle (the flame, the bubbles and the frame counter animate all the time), and XCTest
    /// waits for idle before every tap. Without this every step waits forever.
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

    private func open(_ panel: String) {
        let row = app.buttons[panel].firstMatch
        for _ in 0..<3 where !row.exists {
            let menu = app.buttons["Menu"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 20), "the menu")
            menu.tap()
            _ = row.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(row.exists, "the drawer's \(panel)")
        row.tap()
        let bar = app.navigationBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "\(panel) opened")
        // Full height, so more of the panel is on screen.
        bar.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 0.8)
    }

    private func close() {
        let panel = app.collectionViews["panel"]
        for _ in 0..<3 where panel.exists {
            // Drag the sheet down by its title bar, all the way off the screen.
            let bar = app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            bar.press(forDuration: 0.1, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: 900)))
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertFalse(panel.exists, "the panel closed")
    }

    /// Walks down the whole panel, calling `body` once for each segmented picker (by its segments' names) and each
    /// switch (by its label) on screen.
    private func eachControl(_ body: (String, XCUIElement) -> Void) {
        let panel = app.collectionViews["panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "the panel's list")
        var seen = Set<String>()
        var lastScreen = ""
        // Clear of the home bar at the bottom of the screen, where a tap goes to the system instead of the control.
        let bottom = app.windows.firstMatch.frame.maxY - 60
        for _ in 0..<40 {
            var screen: [String] = []
            for picker in panel.segmentedControls.allElementsBoundByIndex where picker.isHittable && picker.frame.maxY < bottom {
                let k = picker.buttons.allElementsBoundByIndex.map(\.label).joined(separator: "|")
                screen.append(k)
                if !k.isEmpty, seen.insert(k).inserted { body(k, picker) }
            }
            for toggle in panel.switches.allElementsBoundByIndex where toggle.isHittable && toggle.frame.maxY < bottom {
                let k = toggle.label
                screen.append(k)
                if !k.isEmpty, seen.insert(k).inserted { body(k, toggle) }
            }
            // The bottom of the panel: a swipe no longer moves the list.
            let first = panel.cells.firstMatch
            let now = "\(first.label)@\(first.frame.minY)|" + screen.joined(separator: ",")
            if now == lastScreen { break }
            lastScreen = now
            panel.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)   // let the list stop, so the next tap isn't taken as a stop
        }
    }

    private func value(_ control: XCUIElement) -> String {
        if control.elementType == .switch { return (control.value as? String) ?? "?" }
        return control.buttons.allElementsBoundByIndex.first { $0.isSelected }?.label ?? "?"
    }

    /// Taps, then watches the control for 1.5 seconds. Tim's bug: it moves to the new value, then jumps back by itself.
    /// That fails at once. On the simulator the jump back often comes before the first look, so the control never
    /// seems to move: that fails too. One retry is allowed for a tap the list took as "stop scrolling".
    private func tapAndWatch(_ k: String, _ tap: () -> Void, shows: () -> Bool) {
        var tries: [[Bool]] = []
        for _ in 0..<2 {
            tap()
            var seen: [Bool] = []
            let start = Date()
            while Date().timeIntervalSince(start) < 1.5 { seen.append(shows()) }
            if let first = seen.firstIndex(of: true) {
                XCTAssertFalse(seen[first...].contains(false), "\(k): moved, then jumped back by itself \(seen)")
                return
            }
            tries.append(seen)
        }
        XCTFail("\(k): never took the tap, twice \(tries)")
    }

    /// Flips every control quickly, checking no flip jumps back, and leaves each one on a value other than where it
    /// started (so a fall back would show later). Returns what each should now show.
    private func flipAll() -> [String: String] {
        var expected: [String: String] = [:]
        eachControl { k, control in
            if control.elementType == .switch {
                for _ in 0..<3 {
                    let before = value(control)
                    // The switch itself sits at the row's right end (a tap on the label does nothing).
                    tapAndWatch(k, { control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() },
                                shows: { value(control) != before })
                }
            } else {
                let segments = control.buttons.allElementsBoundByIndex
                for round in 0..<2 {
                    for s in (round % 2 == 0 ? Array(segments.indices) : segments.indices.reversed())
                    where !segments[s].isSelected {
                        tapAndWatch("\(k) → \(segments[s].label)", { segments[s].tap() }, shows: { segments[s].isSelected })
                    }
                }
                let last = segments[segments.count - 1]
                if !last.isSelected { tapAndWatch("\(k) → \(last.label)", { last.tap() }, shows: { last.isSelected }) }
            }
            expected[k] = value(control)
        }
        return expected
    }

    private func check(_ expected: [String: String], _ when: String) {
        var found: [String: String] = [:]
        eachControl { k, control in found[k] = value(control) }
        XCTAssertFalse(found.isEmpty, "controls found \(when)")
        for (k, v) in expected where found[k] != nil {
            XCTAssertEqual(found[k], v, "\(k): kept \(when)")
        }
    }

    private func checkStays(_ panel: String) {
        open(panel)
        let expected = flipAll()
        XCTAssertFalse(expected.isEmpty, "\(panel) has pickers")
        close()
        open(panel)
        check(expected, "after closing and opening the panel again")
        close()
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        open(panel)
        check(expected, "after the app went to the background")
        close()
    }

    func testStreakPanelKeepsPicks() { checkStays("Streak moments") }

    func testTuningPanelKeepsPicks() { checkStays("Settings") }
}
