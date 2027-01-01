import XCTest

/// Changing a chat card by hand, then promising it (spec 010, "Changing a card by hand"). Run by hand with the "Nudge
/// Journeys" scheme against `pnpm dev`, like the other journeys. The card comes from `-sample-chat`: the local API has
/// no AI key.
final class ChatCardEditJourneyTests: XCTestCase {
    /// The card has nobody on it, so it asks "Who's it for?" and Promise it waits until Jane is picked. With the keyboard
    /// down, tap the day, pick another on the tray, ✓; tap the words, add to them, Return; tap Evening; count it as
    /// Give; Promise it. Break: a promise for nobody sent to the server, which refuses it, a tray pick not reaching the card, the row being changed under
    /// the tray or the card's words under the header, Return not keeping the words, the card changing height at any step
    /// (everything under it would jump), or a saved card's rows still being buttons.
    @MainActor
    func testChangeTheDayAndTheWordsThenPromiseIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        addJane(app)
        bar.tap()

        let (sample, pick) = Self.days()
        let dayRow = app.buttons[Self.short(sample)]
        XCTAssertTrue(dayRow.waitForExistence(timeout: 5), "The chat should open on the sample card")
        let height = cardHeight(app)

        // With the keyboard down the tray takes its space: the hardest case for keeping the row in sight.
        // (With the simulator's hardware keyboard it never shows.)
        if app.keyboards.firstMatch.exists {
            let chat = app.scrollViews.firstMatch
            chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "A drag should drop the keyboard")
            // The drag also scrolled the chat up: back to the newest, where the card is. The chat runs on behind the
            // box, where a row still counts as hittable but the box gets the tap.
            for _ in 0..<5 where !(dayRow.exists && dayRow.frame.maxY < topOfTheBox(app)) { chat.swipeUp() }
        }
        dayRow.tap()
        let trayBar = app.staticTexts["Changing the day"]
        XCTAssertTrue(trayBar.waitForExistence(timeout: 3), "The day tray should open")
        Thread.sleep(forTimeInterval: 0.6)
        // The card is taller than the room over the tray, so it shows from its top.
        let what = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dinner with Noah'")).firstMatch
        XCTAssertGreaterThanOrEqual(
            what.frame.minY, app.buttons["Done"].firstMatch.frame.maxY, "What it's for should stay in sight")
        XCTAssertLessThanOrEqual(dayRow.frame.maxY, trayBar.frame.minY, "The day's row should stay above the tray")
        app.buttons[Self.wide(pick)].firstMatch.tap()
        attachScreenshot(named: "1-day-tray")
        app.buttons["Keep it"].firstMatch.tap()
        XCTAssertTrue(app.buttons[Self.short(pick)].waitForExistence(timeout: 3), "The card should show the new day")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Changing the day shouldn't change the card's height")

        what.tap()
        XCTAssertTrue(app.staticTexts["Changing the words"].waitForExistence(timeout: 3), "The box should edit them")
        attachScreenshot(named: "2-words")
        app.typeText(" at Lucia's")
        app.typeText("\n")
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dinner with Noah at Lucia'")).firstMatch
                .waitForExistence(timeout: 3), "Return should keep the words")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Changing the words shouldn't change the card's height")

        XCTAssertFalse(app.buttons["Promise it"].firstMatch.isEnabled, "Promise it should wait for a friend")
        app.buttons.matching(NSPredicate(format: "label CONTAINS \"Who's it for?\"")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Jane"].firstMatch.waitForExistence(timeout: 3), "The tray should show your friends")
        attachScreenshot(named: "3-who-tray")
        let who = app.buttons.matching(NSPredicate(format: "label CONTAINS \"Who's it for?\"")).firstMatch.frame
        XCTAssertGreaterThanOrEqual(who.minY, app.buttons["Done"].firstMatch.frame.maxY, "Its row should stay in sight")
        XCTAssertLessThanOrEqual(who.maxY, app.staticTexts["Changing who it's for"].frame.minY, "Not under the tray")
        app.buttons["Jane"].firstMatch.tap()
        app.buttons["Keep it"].firstMatch.tap()
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Picking who shouldn't change the card's height")

        // Time of day (specs/012-reminders, point 7): one tap picks the evening, with no tray.
        let evening = app.buttons["Evening"]
        evening.tap()
        XCTAssertTrue(waitUntil(5) { evening.isSelected }, "A tap should pick the evening")
        XCTAssertTrue(app.staticTexts["Reminds you at 5 PM"].exists, "The card should say when it reminds you")
        attachScreenshot(named: "3b-evening")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Picking the evening shouldn't change the card's height")

        // Counts as (specs/022-ways-to-catch-up, point 2): its tiles open in the card, in sight, and a pick closes them.
        let countsAs = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Counts as'")).firstMatch
        countsAs.tap()
        let give = app.buttons["Give, 40 stars"].firstMatch
        XCTAssertTrue(give.waitForExistence(timeout: 3), "Counts as should open its tiles")
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(named: "3c-counts-as")
        XCTAssertLessThan(
            app.buttons["Think of them, 10 stars"].firstMatch.frame.maxY, topOfTheBox(app),
            "The last tile should be over the box")
        give.tap()
        XCTAssertTrue(app.buttons["Counts as Give"].waitForExistence(timeout: 3), "The card should count as Give")
        XCTAssertTrue(give.waitForNonExistence(timeout: 3), "A pick should close the tiles")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Closed, the card should be its old height")
        // Promise it closes them too, or the card would shrink as it saves.
        countsAs.tap()
        XCTAssertTrue(give.waitForExistence(timeout: 3), "Counts as should open again")
        app.buttons["Promise it"].firstMatch.tap()
        let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Promised · Dinner with Noah at'"))
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 10), "The button's row should become the saved line")
        attachScreenshot(named: "4-saved")
        XCTAssertFalse(app.buttons[Self.short(pick)].exists, "A saved card's day shouldn't be a button")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "Saving shouldn't change the card's height")
    }

    /// How often a card repeats (specs/016-repeats, rule 10): the tray opens over the card, a pick shows on it at once,
    /// × puts it back, and Promise it and Remind me make the repeats. Break: the row under the tray, the card changing
    /// height as you pick, or the server refusing what the card sends.
    @MainActor
    func testChangeHowOftenThenPromiseIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat", "-sample-repeats"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        add("June", app)
        bar.tap()

        let row = { (words: String) in
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        }
        // The card's own row: the tray's chips say "Every day" too.
        let repeats = { (words: String) in
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Repeats' AND label CONTAINS %@", words))
                .firstMatch
        }
        let tray = app.staticTexts["How it repeats"]
        // A tap on the card before the tray is away only leaves it.
        let putBack = {
            app.buttons["Put it back"].firstMatch.tap()
            XCTAssertTrue(tray.waitForNonExistence(timeout: 3), "× should close the tray")
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row("Repeats?").waitForExistence(timeout: 5), "The chat should open on the sample cards")
        scrollBack(to: row("Repeats?"), in: app)
        row("Repeats?").tap()
        XCTAssertTrue(tray.waitForExistence(timeout: 3), "The tray should open")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertLessThanOrEqual(
            repeats("Never").frame.maxY, tray.frame.minY, "The row should stay above the tray, at Never like it")
        attachScreenshot(named: "1-tray-needed")
        putBack()
        XCTAssertTrue(row("Repeats?").exists, "× should ask again")
        attachScreenshot(named: "2-needed")

        scrollBack(to: row("Every day"), in: app)
        attachScreenshot(named: "3-reminder")
        row("Every day").tap()
        XCTAssertTrue(tray.waitForExistence(timeout: 3), "A reminder's row should open it too")
        attachScreenshot(named: "4-tray-reminder")
        putBack()
        app.buttons["Remind me"].firstMatch.tap()
        XCTAssertTrue(saved("Reminder set", app).waitForExistence(timeout: 10), "The reminder should be saved")
        attachScreenshot(named: "5-reminder-saved")

        // Its own row first: the newer card asks who it's for too.
        scrollBack(to: row("Every Tue"), in: app)
        scrollBack(to: row("Who's it for?"), in: app)
        row("Who's it for?").tap()
        app.buttons["June"].firstMatch.tap()
        app.buttons["Keep it"].firstMatch.tap()
        attachScreenshot(named: "6-promise")
        let height = cardHeight(app)
        row("Every Tue").tap()
        XCTAssertTrue(tray.waitForExistence(timeout: 3), "The tray should open")
        app.buttons["Every day"].firstMatch.tap()
        XCTAssertLessThanOrEqual(
            repeats("Every day").frame.maxY, tray.frame.minY, "The row should stay above the tray")
        attachScreenshot(named: "7-tray-promise")
        putBack()
        XCTAssertTrue(row("Every Tue").exists, "× should put Every Tue back")
        XCTAssertEqual(cardHeight(app), height, accuracy: 1, "A look at the tray shouldn't change the card's height")
        app.buttons["Promise it"].firstMatch.tap()
        XCTAssertTrue(saved("Promised · Gym with June", app).waitForExistence(timeout: 10), "It should be promised")
        attachScreenshot(named: "8-promise-saved")
    }

    @MainActor
    private func saved(_ words: String, _ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    /// Scrolls to an earlier card, its top under the bar.
    @MainActor
    private func scrollBack(to row: XCUIElement, in app: XCUIApplication) {
        let chat = app.scrollViews.firstMatch
        for _ in 0..<20 where !row.exists || row.frame.minY < app.frame.height * 0.25 {
            chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
                forDuration: 0.1, thenDragTo: chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// Typed with the on-screen keys, as a person does (typeText hides the simulator's keyboard): the words stop at 40,
    /// as the card's do; Details grows upward to 5 lines with its whole first line under the bar. Break: the box
    /// showing more words than the card keeps, or Details staying 2 lines tall with its top line cut in half (QA text
    /// sweep, 2026-12-22, bugs 4 and 7). Then from typing to a tray and back. Break: the keyboard coming up again by
    /// itself as the tray closes.
    @MainActor
    func testTheWordsStopAt40AndDetailsGrows() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()

        let words = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dinner with Noah'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The chat should open on the sample card")
        words.tap()
        XCTAssertTrue(app.staticTexts["Changing the words"].waitForExistence(timeout: 3), "The box should edit them")
        tapKeys(" and Sam at the new ramen place on Main", in: app)
        let box = focused(app)
        XCTAssertEqual((box.value as? String)?.count, 40, "The box should stop at 40, as the card does")
        attachScreenshot(named: "words-at-40")
        tapKeys("\n", in: app)

        let row = detailsRow(app)
        scrollAboveTheBox(row, in: app)
        row.tap()
        let title = app.staticTexts["Adding details"]
        XCTAssertTrue(title.waitForExistence(timeout: 3), "The box should edit Details")
        let oneLine = focused(app).frame.height
        tapKeys("Ask about the new job and bring the book he lent me back before we leave for the game", in: app)
        let details = focused(app)
        XCTAssertGreaterThan(details.frame.height, oneLine * 2.5, "Details should grow to more than 2 lines")
        XCTAssertGreaterThanOrEqual(details.frame.minY, title.frame.maxY, "Its first line should sit under the bar")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard should stay up")
        attachScreenshot(named: "details-grown")

        app.buttons["Keep it"].firstMatch.tap()
        let who = app.buttons.matching(NSPredicate(format: "label CONTAINS \"Who's it for?\"")).firstMatch
        // Scrolled to by hand: a tap that has to scroll first lands while the chat still moves. Held at the end, or the
        // chat coasts on and leaves the row under the box.
        for _ in 0..<3 where who.frame.minY < app.buttons["Done"].firstMatch.frame.maxY {
            let chat = app.scrollViews.firstMatch
            chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(
                forDuration: 0.1, thenDragTo: chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        who.tap()
        XCTAssertTrue(app.staticTexts["Changing who it's for"].waitForExistence(timeout: 3), "The tray should open")
        app.buttons["Put it back"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard should stay down after a tray")
    }

    /// The ⋯ menu with a card's words open. Break: Clear chat leaving the keyboard up when it was down before or the
    /// chat blank, or "Tell Nudge something" typing onto the card.
    @MainActor
    func testTheMenuLeavesTheWordsFirst() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session", "-sample-chat"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        bar.tap()
        let words = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dinner with Noah'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5), "The chat should open on the sample card")
        let title = app.staticTexts["Changing the words"]
        let keys = app.keyboards.firstMatch

        words.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 3), "The box should edit them")
        app.buttons["More"].firstMatch.tap()
        app.buttons["What Nudge knows"].firstMatch.tap()
        let tell = app.buttons["Tell Nudge something about you"].firstMatch
        XCTAssertTrue(tell.waitForExistence(timeout: 10), "What Nudge knows should open")
        tell.tap()
        XCTAssertTrue(keys.waitForExistence(timeout: 5), "The keyboard should come up")
        XCTAssertFalse(title.exists, "For your message, not the card's words")
        attachScreenshot(named: "tell-nudge")

        let chat = app.scrollViews.firstMatch
        chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(keys.waitForNonExistence(timeout: 3), "A drag should drop the keyboard")
        scrollAboveTheBox(words, in: app)
        words.tap()
        XCTAssertTrue(keys.waitForExistence(timeout: 5), "The words bring it up")
        app.buttons["More"].firstMatch.tap()
        app.buttons["Clear chat"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Cancel"].exists || app.staticTexts["Clear chat?"].waitForExistence(timeout: 3))
        let confirm = app.buttons.matching(identifier: "Clear chat")
        confirm.element(boundBy: confirm.count - 1).tap()
        XCTAssertTrue(app.staticTexts["Here's a plan."].waitForNonExistence(timeout: 3), "The chat should clear")
        let idea = app.buttons.matching(
            NSPredicate(format: "label MATCHES '(Dinner with|Coffee with|Ideas for|Remind me) .*|.* got the job'")
        ).firstMatch
        XCTAssertTrue(idea.waitForExistence(timeout: 3) && idea.isHittable, "The ideas should show")
        XCTAssertTrue(keys.waitForNonExistence(timeout: 3), "The keyboard should go back down")
        attachScreenshot(named: "cleared")
    }

    /// The same promise twice in one chat: the second Promise it says you already promised this, in the buttons' place,
    /// and tapping it again makes the copy. Needs an AI key, or a stand-in that answers "dinner" with a card for nobody.
    /// Break: a second copy with no warning, the card or the chat moving when the line shows, or no way to go on.
    @MainActor
    func testPromisingTheSameThingAgainAsksFirst() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()
        app.buttons["test-sign-in-button"].tap()
        let bar = app.buttons["Tell Nudge anything"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "Today should show the action bar")
        addJane(app)
        bar.tap()
        tapKeys("Dinner friday", in: app)
        app.buttons["Send"].firstMatch.tap()
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "The first send asks for the OK")
        allow.tap()
        promiseToJane(app)
        let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Promised · '"))
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 10), "The first one should save")

        app.textFields.matching(NSPredicate(format: "placeholderValue == 'Tell Nudge anything…'")).firstMatch.tap()
        tapKeys("Dinner friday", in: app)
        app.buttons["Send"].firstMatch.tap()
        promiseToJane(app)
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You already promised this'"))
            .firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "The second one should ask first")
        attachScreenshot(named: "already-promised")
        XCTAssertEqual(lastWhat(app), whatBefore, accuracy: 1, "The line shouldn't move the card")
        newestPromiseIt(app)?.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 10), "Promise it again should make it")
        XCTAssertTrue(waitUntil(5) { saved.count >= 2 }, "The second card should show it's promised too")
        attachScreenshot(named: "promised-again")
    }

    /// Where the newest card's words were just before its Promise it was tapped.
    @MainActor private var whatBefore: CGFloat = 0

    @MainActor
    private func lastWhat(_ app: XCUIApplication) -> CGFloat {
        app.staticTexts.matching(NSPredicate(format: "label == 'What'")).allElementsBoundByIndex.map(\.frame.minY).max()
            ?? 0
    }

    /// The lowest Promise it a tap can reach: a saved card keeps its own, unseen, and with a line up it's the link.
    @MainActor
    private func newestPromiseIt(_ app: XCUIApplication) -> XCUIElement? {
        let all = app.buttons.matching(identifier: "Promise it").allElementsBoundByIndex
        return (all.filter(\.isHittable).last) ?? all.last
    }

    /// Picks Jane on the newest card, then Promise it.
    @MainActor
    private func promiseToJane(_ app: XCUIApplication) {
        let who = app.buttons.matching(NSPredicate(format: "label CONTAINS \"Who's it for?\"")).firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 15), "Nudge should answer with a card for nobody")
        // With the keyboard up the card runs on behind the box: a drag drops it.
        if app.keyboards.firstMatch.exists {
            app.scrollViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "A drag should drop the keyboard")
        }
        scrollAboveTheBox(who, in: app)
        who.tap()
        XCTAssertTrue(
            app.staticTexts["Nobody picked yet"].waitForExistence(timeout: 3), "The tray says nobody's picked")
        app.buttons["Jane"].firstMatch.tap()
        app.buttons["Keep it"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Promise it"].firstMatch.waitForExistence(timeout: 3), "Promise it should show")
        guard let promise = newestPromiseIt(app) else { return }
        scrollAboveTheBox(promise, in: app)
        Thread.sleep(forTimeInterval: 1)
        whatBefore = lastWhat(app)
        promise.tap()
    }

    /// The chat's box, with the edge around its words.
    @MainActor
    private func topOfTheBox(_ app: XCUIApplication) -> CGFloat { app.textFields.firstMatch.frame.minY - 24 }

    /// Scrolls up until a button clears the box, where a tap would land on the box instead.
    @MainActor
    private func scrollAboveTheBox(_ button: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 where button.frame.maxY > topOfTheBox(app) {
            // From inside the chat, above the keyboard.
            let chat = app.scrollViews.firstMatch
            chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                .press(forDuration: 0.1, thenDragTo: chat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)))
        }
    }

    @MainActor
    private func addJane(_ app: XCUIApplication) { add("Jane", app) }

    /// Adds `name` from the empty Today, then goes back to Today.
    @MainActor
    private func add(_ name: String, _ app: XCUIApplication) {
        let buttons = app.buttons.matching(NSPredicate(format: "label == 'Add a friend'"))
        XCTAssertTrue(waitUntil { buttons.allElementsBoundByIndex.contains { $0.isHittable } }, "Add a friend")
        buttons.allElementsBoundByIndex.first { $0.isHittable }?.tap()
        app.textFields["First name"].typeText("\(name)\n")
        let close = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close friends'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Next should ask how close you are")
        close.tap()
        app.buttons["Add \(name)"].tap()
        XCTAssertTrue(app.buttons["Add \(name)"].waitForNonExistence(timeout: 10), "The add-friend sheet should close")
        // The tab bar's Today is the lowest button with that name.
        app.buttons.matching(NSPredicate(format: "label == 'Today'")).allElementsBoundByIndex
            .max { $0.frame.minY < $1.frame.minY }?.tap()
    }

    private func waitUntil(_ timeout: TimeInterval = 20, _ condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while Date.now < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return condition()
    }

    /// Taps each letter on the on-screen keyboard; "\n" is Return.
    @MainActor
    private func tapKeys(_ text: String, in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "The on-screen keyboard should be up")
        for letter in text {
            let name = letter == " " ? "space" : letter == "\n" ? "Return" : String(letter)
            var key = keyboard.keys[name]
            if !key.exists { key = keyboard.keys[name.lowercased()] }
            if !key.exists { key = keyboard.buttons[name] }
            if !key.exists && letter == "\n" { key = keyboard.buttons["Done"] }
            XCTAssertTrue(key.exists, "No key \(name)")
            key.tap()
        }
    }

    @MainActor
    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
    }

    /// From the words' top to the Details row's bottom: the card's rows, which keep one height. Read once the card is
    /// still: it slides with a tray that closes, and the two ends are read one after the other.
    @MainActor
    private func cardHeight(_ app: XCUIApplication) -> CGFloat {
        let what = app.staticTexts["What"].firstMatch
        var top = CGFloat.infinity
        for _ in 0..<10 where what.frame.minY != top {
            top = what.frame.minY
            Thread.sleep(forTimeInterval: 0.2)
        }
        return detailsRow(app).frame.maxY - top
    }

    /// The card's last row.
    @MainActor
    private func detailsRow(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Add details' OR label == 'No details'")).firstMatch
    }

    /// The sample card's day (two days from today) and a day in the same week to move it to.
    private static func days() -> (sample: Date, pick: Date) {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        // The app's day starts at 3 AM.
        let today = calendar.startOfDay(for: Date().addingTimeInterval(-3 * 3600))
        let sample = calendar.date(byAdding: .day, value: 2, to: today)!
        let monday = calendar.component(.weekday, from: sample) == 2
        return (sample, calendar.date(byAdding: .day, value: monday ? 1 : -1, to: sample)!)
    }

    /// "Fri, Dec 18", as the card's day row says it.
    private static func short(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Friday, December 18", as the day picker reads a day.
    private static func wide(_ day: Date) -> String { day.formatted(.dateTime.weekday(.wide).month(.wide).day()) }

    @MainActor
    private func attachScreenshot(named name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
