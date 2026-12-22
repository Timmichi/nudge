import SwiftUI
import UIKit

/// The most characters a reminder's What can have, as the server checks it (`specs/012-reminders/plan.md`).
public let reminderWhatLimit = 140

extension ReminderFields where What == ReminderTextField, Details == ReminderTextField {
    /// - Parameters:
    ///   - time: the time chip's words ("10:41 AM", "Fri · 9 AM +1", "No day yet").
    ///   - happens: WHEN IT HAPPENS ("Sat, Mar 28"), or nil when it isn't set: "+ When it happens" shows.
    ///   - showsDetails: Details is open; otherwise "+ Details" shows, and `addDetails` opens it.
    public init(
        what: Binding<String>, details: Binding<String>, time: String, happens: String?, who: ReminderFor,
        showsDetails: Bool, changeTime: @escaping () -> Void, changeHappens: @escaping () -> Void,
        changeWho: @escaping () -> Void, addDetails: @escaping () -> Void
    ) {
        self.init(
            time: time, happens: happens, who: who, showsDetails: showsDetails, changeTime: changeTime,
            changeHappens: changeHappens, changeWho: changeWho, addDetails: addDetails,
            what: ReminderTextField(text: what, prompt: "What do you want to remember?", limit: reminderWhatLimit),
            details: ReminderTextField(text: details, prompt: "Optional", limit: nil))
    }
}

/// What or Details typed on the reminder card. What (with a limit) is one line of words, as a promise's title: Return
/// puts the keyboard away rather than adding a line, and typing or pasting stops at the limit. Details takes any length
/// and Return adds a line. Both wrap when long.
public struct ReminderTextField: View {
    @Binding var text: String
    let prompt: String
    let limit: Int?

    public var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(NudgeColor.quiet), axis: .vertical)
            .submitLabel(limit == nil ? .return : .done)
            // Corrected after the change lands, not in the binding, so the field redraws with what's kept.
            .onChange(of: text) { _, typed in
                guard let limit else { return }
                let fitted = Self.fitted(typed, limit: limit)
                if fitted != typed { text = fitted }
                if typed.contains(where: \.isNewline) {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
    }

    /// One line, at most `limit` code points (as the database counts them, so an emoji of several counts as several).
    public nonisolated static func fitted(_ typed: String, limit: Int) -> String {
        // Each line break, "\r\n" too, becomes one space; one at the end goes.
        var fitted = typed.split(whereSeparator: \.isNewline).joined(separator: " ")
        while fitted.unicodeScalars.count > limit { fitted.removeLast() }
        return fitted
    }
}
