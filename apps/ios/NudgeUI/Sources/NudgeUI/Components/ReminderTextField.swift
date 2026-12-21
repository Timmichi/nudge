import SwiftUI

/// The most characters a reminder's What can have, as the server checks it (`specs/012-reminders/plan.md`).
public let reminderWhatLimit = 140

extension ReminderFields where What == ReminderTextField, Details == ReminderTextField {
    /// - Parameters:
    ///   - time: the time chip's words ("10:41 AM", "Fri · 9 AM +1", "No day yet").
    ///   - happens: WHEN IT HAPPENS ("Sat, Mar 28"), or nil when it isn't set: "+ When it happens" shows.
    ///   - showsDetails: Details is open; otherwise "+ Details" shows, and `addDetails` opens it.
    ///   - whatTyping, detailsTyping: give a field the keyboard, and say when it has it.
    ///   - onReturn: Return was pressed in What (the card saves once What has words, Tim 2026-12-21).
    public init(
        what: Binding<String>, details: Binding<String>, time: String, happens: String?, who: ReminderFor,
        showsDetails: Bool, whatTyping: FocusState<Bool>.Binding, detailsTyping: FocusState<Bool>.Binding,
        onReturn: @escaping () -> Void, changeTime: @escaping () -> Void, changeHappens: @escaping () -> Void,
        changeWho: @escaping () -> Void, addDetails: @escaping () -> Void
    ) {
        self.init(
            time: time, happens: happens, who: who, showsDetails: showsDetails, changeTime: changeTime,
            changeHappens: changeHappens, changeWho: changeWho, addDetails: addDetails,
            what: ReminderTextField(
                text: what, prompt: "What do you want to remember?", limit: reminderWhatLimit, typing: whatTyping,
                onReturn: onReturn),
            details: ReminderTextField(text: details, prompt: "Optional", limit: nil, typing: detailsTyping))
    }
}

/// What or Details typed on the reminder card. What (with a limit) is one line of words, as a promise's title: Return
/// runs `onReturn` (the card saves) rather than adding a line, and typing or pasting stops at the limit; a paste on
/// several lines becomes one. Details takes any length and Return adds a line. Both wrap when long.
public struct ReminderTextField: View {
    @Binding var text: String
    let prompt: String
    let limit: Int?
    let typing: FocusState<Bool>.Binding
    var onReturn: () -> Void = {}

    public var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(NudgeColor.quiet), axis: .vertical)
            .submitLabel(limit == nil ? .return : .done)
            .focused(typing)
            // Corrected after the change lands, not in the binding, so the field redraws with what's kept.
            .onChange(of: text) { old, typed in
                guard let limit else { return }
                let fitted = Self.fitted(typed, limit: limit)
                if fitted != typed { text = fitted }
                // Return at the end of the words. Typed fast, the last letters can arrive with it in one change.
                if typed.last?.isNewline == true, !old.contains(where: \.isNewline),
                    typed.dropLast().hasPrefix(old)
                {
                    onReturn()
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
