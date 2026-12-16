import NudgeUI
import Testing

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
}
