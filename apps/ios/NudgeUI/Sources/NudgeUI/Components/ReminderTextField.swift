import SwiftUI

/// The most characters a reminder's What can have, as the server checks it (`specs/012-reminders/plan.md`).
public let reminderWhatLimit = 140

extension ReminderFields where Details == ReminderTextField {
    /// - Parameters:
    ///   - day: the day it's for ("For Thu, Dec 24", "For today, Tue Dec 22"); nil for No day yet, which shows no ping
    ///     rows.
    ///   - pings: each ping in words, soonest first; [] shows "No ping" and "+ Add a ping".
    ///   - lit: the ping being changed in the picker tray; nil for none.
    ///   - who: the friend it's about; nil shows no face. `removeWho` is their ×.
    ///   - unsure: a name two friends share ("Sam"), with nobody picked: "Sam?". Needs `pickWho`.
    ///   - pickWho: opens the picker, from the name, "Sam?" or the empty spot; nil when the screen can't pick a friend.
    ///   - showsDetails: Details is open; otherwise "+ Details" shows, and `addDetails` opens it.
    ///   - repeats: how often it comes back; nil for no Repeats row. With No day yet there's none either.
    ///     `changeRepeats` opens its tray.
    ///   - changeDay: nil when the day can't be changed, so its row has no link.
    ///   - detailsTyping: give Details the keyboard, and say when it has it.
    public init(
        details: Binding<String>, day: String?, pings: [ReminderPingLine], lit: Int?, who: Bubble.Person?,
        unsure: String? = nil, showsDetails: Bool, repeats: RepeatsLine? = nil,
        detailsTyping: FocusState<Bool>.Binding, changeDay: (() -> Void)?, changePing: @escaping (Int) -> Void,
        addPing: @escaping () -> Void, pickWho: (() -> Void)? = nil, removeWho: @escaping () -> Void,
        addDetails: @escaping () -> Void, changeRepeats: @escaping () -> Void = {}
    ) {
        self.init(
            day: day, pings: pings, lit: lit, who: who, unsure: unsure, showsDetails: showsDetails,
            repeats: repeats, changeRepeats: changeRepeats, changeDay: changeDay, changePing: changePing,
            addPing: addPing, pickWho: pickWho, removeWho: removeWho, addDetails: addDetails,
            details: ReminderTextField(text: details, prompt: "Optional", typing: detailsTyping))
    }
}

/// Details typed on the reminder card: up to 2,000 characters, Return adds a line, and it wraps when long. Near the
/// end it says how many are left, and typing or pasting past it stops there (the server refuses more). The rules for
/// What, one line of at most 140 code points where Return saves, are here too: the card's title and a tray row's words
/// use them.
public struct ReminderTextField: View {
    @Binding var text: String
    let prompt: String
    let typing: FocusState<Bool>.Binding

    /// The most details the server keeps: 2,000 UTF-16 units (a JavaScript string's length).
    public nonisolated static let detailsLimit = 2000
    nonisolated static let counterFrom = 1800

    public var body: some View {
        VStack(alignment: .trailing, spacing: NudgeSpace.xs) {
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(NudgeColor.quiet), axis: .vertical)
                // Up to five lines, then it scrolls inside: longer would push the counter and the day under the keyboard.
                .lineLimit(1...5)
                .submitLabel(.return)
                .focused(typing)
                .onChange(of: text, initial: true) { _, typed in
                    let fitted = Self.fittedDetails(typed)
                    if fitted != typed { text = fitted }
                }
            if let counter = Self.counter(for: text) {
                Text(counter).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityLabel(counter.replacingOccurrences(of: "left", with: "characters left"))
            }
        }
    }

    /// "120 left", from 1,800 characters on; nil before.
    public nonisolated static func counter(for details: String) -> String? {
        let count = details.utf16.count
        return count >= counterFrom ? "\(max(0, detailsLimit - count).formatted()) left" : nil
    }

    /// The details cut to 2,000 UTF-16 units, never in the middle of a character.
    public nonisolated static func fittedDetails(_ typed: String) -> String {
        guard typed.utf16.count > detailsLimit else { return typed }
        var fitted = typed
        while fitted.utf16.count > detailsLimit { fitted.removeLast() }
        return fitted
    }

    /// Return in What, wherever the cursor is: what's new ends in the only line break. Typed fast, the last letters
    /// arrive with it in one change; autocorrect or a text shortcut can swap the last word as it's pressed. More than a
    /// few letters that replace nothing, or more than a word, are a paste. (Over one word, it looks like a shortcut.) So is
    /// one the field sends again before it redraws: its line break is a space in `old` by then.
    public nonisolated static func returned(old: String, typed: String) -> Bool {
        guard !old.contains(where: \.isNewline), String(typed.map { $0.isNewline ? " " : $0 }) != old
        else { return false }
        let before = zip(old, typed).prefix { $0 == $1 }.count
        let after = zip(old.dropFirst(before).reversed(), typed.dropFirst(before).reversed()).prefix { $0 == $1 }.count
        let new = typed.dropFirst(before).dropLast(after)
        guard new.last?.isNewline == true, new.filter(\.isNewline).count == 1 else { return false }
        let swapped = old.dropFirst(before).dropLast(after)
        return new.count <= 3 || (!swapped.isEmpty && !swapped.contains(" "))
    }

    /// One line, at most `limit` code points (as the database counts them, so an emoji of several counts as several).
    public nonisolated static func fitted(_ typed: String, limit: Int) -> String {
        // Each line break, "\r\n" too, becomes one space; one at the end goes.
        var fitted = typed.split(whereSeparator: \.isNewline).joined(separator: " ")
        while fitted.unicodeScalars.count > limit { fitted.removeLast() }
        return fitted
    }
}

extension View {
    /// What's typing rules for a tray row's words: one line, at most `limit`, and Return runs `onReturn` rather than
    /// adding a line. Corrected after the change lands, not in the binding, so the field redraws with what's kept:
    /// fitted in the binding, a paste past the limit stayed on screen whole while only 140 were kept.
    func oneLine(_ text: Binding<String>, limit: Int, onReturn: @escaping () -> Void) -> some View {
        onChange(of: text.wrappedValue) { old, typed in
            let returned = ReminderTextField.returned(old: old, typed: typed)
            // Return's own line break goes; any other becomes a space.
            let fitted = ReminderTextField.fitted(returned ? typed.filter { !$0.isNewline } : typed, limit: limit)
            if fitted != typed { text.wrappedValue = fitted }
            if returned { onReturn() }
        }
    }
}
