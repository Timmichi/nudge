import NudgeUI
import Testing

@testable import Nudge

/// The reminder card's What (spec F11a: required, one line; `specs/012-reminders/plan.md`: 1 to 140, a database CHECK).
struct ReminderCardTests {
    /// Break: cutting by characters as a person counts them lets 140 family emoji (980 code points) through, which a
    /// CHECK on `char_length` refuses; dropping a pasted line break glues the words either side ("Samthe"); missing a
    /// Windows line break ("\r\n", one Character) leaves What two lines.
    @Test func whatIsOneLineOfAtMost140CodePoints() {
        #expect(ReminderTextField.fitted("Send Sam\nthe photos", limit: 140) == "Send Sam the photos")
        #expect(ReminderTextField.fitted("Send Sam\r\nthe photos", limit: 140) == "Send Sam the photos")
        #expect(ReminderTextField.fitted("Gym\n", limit: 140) == "Gym")
        #expect(
            ReminderTextField.fitted(String(repeating: "a", count: 141), limit: 140)
                == String(repeating: "a", count: 140))
        // A family is 7 code points: 20 of them (140) fit, a 21st doesn't.
        #expect(
            ReminderTextField.fitted(String(repeating: "👨‍👩‍👧‍👦", count: 21), limit: 140)
                == String(repeating: "👨‍👩‍👧‍👦", count: 20))
    }

    // QA 2026-12-22: details over 2,000 failed every save with "Couldn't save" (the server keeps at most 2,000 UTF-16
    // units). They stop at 2,000, a family emoji is never cut in two, and the counter shows from 1,800. Break: a 2,100
    // paste kept whole, an emoji split into its parts, or the counter missing near the end.
    @Test func detailsStopAt2000() {
        let pasted = String(repeating: "a", count: 2100)
        #expect(ReminderTextField.fittedDetails(pasted).utf16.count == 2000)
        #expect(ReminderTextField.fittedDetails("Gate code 4521\nRing twice") == "Gate code 4521\nRing twice")
        let family = "👨‍👩‍👧‍👦"
        let emoji = ReminderTextField.fittedDetails(String(repeating: "a", count: 1995) + family)
        #expect(emoji == String(repeating: "a", count: 1995))
        #expect(ReminderTextField.counter(for: String(repeating: "a", count: 1799)) == nil)
        #expect(ReminderTextField.counter(for: String(repeating: "a", count: 1880)) == "120 left")
        #expect(ReminderTextField.counter(for: pasted.prefix(2000).description) == "0 left")
    }

    /// Return in What saves (Tim, 2026-12-21), wherever the cursor is, and when autocorrect swaps the last word as it's
    /// pressed; a paste that ends in a line break brings more than a few letters and doesn't (from /code-review on
    /// #746). Break: Return counted only at the very end of the words, or a pasted line saving the card.
    @Test func returnInWhatSaves() {
        #expect(ReminderTextField.returned(old: "Call the dentist", typed: "Call the dentist\n"))
        #expect(ReminderTextField.returned(old: "Call the denti", typed: "Call the dentist\n"))
        #expect(ReminderTextField.returned(old: "Call the dentist", typed: "Call\n the dentist"))
        #expect(ReminderTextField.returned(old: "Call the dentsit", typed: "Call the dentist\n"))
        #expect(!ReminderTextField.returned(old: "", typed: "Buy milk\n"))
        #expect(!ReminderTextField.returned(old: "Gym", typed: "Gym\nRun\n"))
    }
}

/// The reminder card's time chip (Tim, 2026-12-21: Remind me folded into the day and time chip).
@MainActor struct ReminderTimeChipTests {
    // Board "Exploring · quick reminders", Mon Dec 21: "10:41 AM" today, "Fri · 9 AM" another day, and the first ping
    // still to come leads. Break: the chip showing a ping already gone by, dropping the day on another day, or hiding
    // that there's a second ping.
    @Test func theChipSaysTheNextPing() throws {
        let nine = try #require(ReminderWords.moment(.init(day: "2026-12-21", time: "09:41")))
        let today = "2026-12-21"
        #expect(ReminderWords.chip([.init(day: today, time: "10:41")], today: today, now: nine) == "10:41 AM")
        #expect(ReminderWords.chip([.init(day: "2026-12-25", time: "09:00")], today: today, now: nine) == "Fri · 9 AM")
        #expect(
            ReminderWords.chip([.init(day: "2026-12-22", time: "09:00")], today: today, now: nine) == "Tomorrow · 9 AM")
        let two: [ReminderItem.Ping] = [
            .init(day: "2026-12-25", time: "09:00"), .init(day: "2026-12-27", time: "09:00"),
        ]
        #expect(ReminderWords.chip(two, today: today, now: nine) == "Fri · 9 AM +1")
        let rang: [ReminderItem.Ping] = [
            .init(day: today, time: "08:00", sent: true), .init(day: today, time: "18:00"),
        ]
        #expect(ReminderWords.chip(rang, today: today, now: nine) == "6 PM +1")
        #expect(ReminderWords.chip([], today: today, now: nine) == "No day yet")
    }
}
