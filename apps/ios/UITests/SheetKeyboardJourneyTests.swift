import XCTest

/// A sheet's buttons with the keyboard up, through the real app, run by hand with the "Nudge Journeys" scheme against
/// `pnpm dev`, like FriendsJourneyTests.
final class SheetKeyboardJourneyTests: XCTestCase {
    /// Tim, 2026-12-14, on TestFlight: tapping What on a new promise brought the keyboard up, and "Promise it" and
    /// "Cancel" rode up with it onto the fields, over "Add a time" and "Counts as", with the fields showing through and
    /// a tap there landing on the buttons. Break: the sheet's buttons losing their backing, so the fields show between
    /// and around them; or the fields no longer scrolling up above them.
    @MainActor
    func testTheKeyboardNeverPutsTheButtonsOverTheFields() throws {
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
        app.textFields["First name"].typeText("Jeun")
        app.buttons["Next"].tap()
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add Jeun"].tap()
        let jeun = app.buttons["Jeun"]
        XCTAssertTrue(jeun.waitForExistence(timeout: 10), "Jeun should be in the list")

        // Tim's steps: Friends → Jeun → Make a promise, then What.
        jeun.press(forDuration: 1)
        app.buttons["Make a promise"].tap()
        let what = app.textFields["What will you do?"]
        XCTAssertTrue(what.waitForExistence(timeout: 5), "Make a promise should open the new promise sheet")
        what.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Tapping What should bring the keyboard up")
        what.typeText("Dinner")
        let promise = app.buttons["Promise it"]
        // The sheet's own Cancel, under Promise it (the Friends page behind has one of its own).
        let cancel = try XCTUnwrap(
            app.buttons.matching(identifier: "Cancel").allElementsBoundByIndex.first {
                $0.frame.minY >= promise.frame.maxY
            })
        // The frames are where things end up; the keyboard can still be sliding in. Wait until Promise it's maroon is
        // drawn where its frame says.
        var screen = try Screen(app)
        for _ in 0..<20 where !screen.isMaroon(at: CGPoint(x: promise.frame.minX + 20, y: promise.frame.midY)) {
            Thread.sleep(forTimeInterval: 0.5)
            screen = try Screen(app)
        }
        XCTAssertTrue(
            screen.isMaroon(at: CGPoint(x: promise.frame.minX + 20, y: promise.frame.midY)),
            "Promise it should be drawn where its frame is, once the keyboard is in")
        attachScreenshot(named: "keyboard-up")

        // Promise it stays reachable while typing, right above the keyboard.
        XCTAssertTrue(promise.isEnabled && promise.isHittable, "Promise it should be tappable with the keyboard up")
        XCTAssertLessThanOrEqual(cancel.frame.maxY, keyboard.frame.minY, "The buttons should sit above the keyboard")

        // Between and around the buttons, nothing of the fields shows: one even backing. Down to just under Cancel:
        // the keyboard's row of suggestions sits above the frame XCUI gives the keyboard.
        let band = CGRect(
            x: 0, y: promise.frame.minY, width: app.frame.width,
            height: cancel.frame.maxY + 8 - promise.frame.minY)
        let showing = screen.standingOut(in: band, except: [promise.frame, cancel.frame])
        XCTAssertLessThan(showing, 0.002, "The fields show through behind the buttons (share of the band)")

        // Every field scrolls up above the buttons, where a tap reaches it.
        app.swipeUp()
        sleep(1)
        let rows = [
            app.buttons["Add a time"], app.buttons["Counts as Meet up"],
            app.textFields.matching(NSPredicate(format: "placeholderValue == 'Optional'")).element(boundBy: 1),
        ]
        for row in rows {
            XCTAssertTrue(row.isHittable, "\(row) should be tappable once scrolled up")
            XCTAssertLessThanOrEqual(row.frame.maxY, promise.frame.minY, "\(row) should sit above the buttons")
        }
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// A screenshot's pixels, read by the point.
private struct Screen {
    private let pixels: [UInt8]
    private let width: Int
    private let scale: CGFloat

    @MainActor init(_ app: XCUIApplication) throws {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        width = image.width
        scale = CGFloat(image.width) / app.frame.width
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        self.pixels = try XCTUnwrap(drawn ? pixels : nil, "The screenshot should be readable")
    }

    /// Red, green and blue at `point`, from 0 to 1.
    private func colour(at point: CGPoint) -> (red: Double, green: Double, blue: Double) {
        let offset = (Int(point.y * scale) * width + Int(point.x * scale)) * 4
        return (Double(pixels[offset]) / 255, Double(pixels[offset + 1]) / 255, Double(pixels[offset + 2]) / 255)
    }

    func isMaroon(at point: CGPoint) -> Bool {
        let colour = colour(at: point)
        return colour.red > 0.5 && colour.green < 0.35
    }

    /// The share of `band`'s pixels, outside `except` (the buttons, with a margin), that stand out from the band's own
    /// colour: a field's words or edges showing through. An even backing has none.
    func standingOut(in band: CGRect, except: [CGRect]) -> Double {
        let skipped = except.map { $0.insetBy(dx: -12, dy: -12) }
        var brightness: [Double] = []
        // Every other point is plenty to catch a line of words, and keeps this quick.
        for y in stride(from: band.minY + 2, to: band.maxY, by: 2) {
            for x in stride(from: band.minX + 24, to: band.maxX - 24, by: 2)
            where !skipped.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) {
                let colour = colour(at: CGPoint(x: x, y: y))
                brightness.append((colour.red + colour.green + colour.blue) / 3)
            }
        }
        let typical = brightness.sorted()[brightness.count / 2]
        return Double(brightness.filter { abs($0 - typical) > 0.25 }.count) / Double(brightness.count)
    }
}
