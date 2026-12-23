import NudgeUI
import SwiftUI

/// A note's title, typed in place on its page (text-field sweep, 2026-12-22). It wraps like the lines under it, so a
/// long title shows whole (100 characters is about 6 lines), and stops at the server's 100 with "9 left" from 90 on.
/// An untitled note shows its day ("Tuesday, Dec 22"); tapping it starts empty, with the day in grey until you type,
/// so your words replace it rather than land in the middle of the date. Return goes on to the first line.
struct NoteTitleField: View {
    /// The title as the page has it: the day's own words, or empty, until renamed.
    let title: String
    /// The day's own title, "Tuesday, Dec 22".
    let dayTitle: String
    let typing: FocusState<String?>.Binding
    /// This field's id among the page's focus ids.
    let id: String
    let rename: (String) -> Void
    /// Return was pressed.
    let returned: () -> Void
    /// What the field shows: the title, or nothing while an untitled note's title has the keyboard.
    @State private var shown = ""
    /// What `show` last put there, so it isn't taken for typing.
    @State private var putThere: String?

    private var hasKeyboard: Bool { typing.wrappedValue == id }

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            TextField("Title", text: $shown, prompt: Text(dayTitle).foregroundStyle(NudgeColor.quiet), axis: .vertical)
                .font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                .focused(typing, equals: id)
                .submitLabel(.next)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("note-title")
                .onChange(of: shown) { old, now in changed(old: old, now) }
                // Words already there stay as they are: autocorrect can swap the last one as the keyboard leaves, before
                // `title` here has it.
                .onChange(of: hasKeyboard) { _, now in
                    if now && untitled(title) { show("") } else if shown.isEmpty { show(words(title)) }
                }
                // Read again (the page loaded, or another phone renamed it): shown unless it's being typed in.
                .onChange(of: title, initial: true) { old, now in
                    if !hasKeyboard || shown == words(old) { show(words(now)) }
                }
            if hasKeyboard { LimitCounter(text: shown, limit: .noteTitle) }
        }
    }

    /// The title as shown while it hasn't the keyboard: the day's own when there's none.
    private func words(_ title: String) -> String { title.isEmpty ? dayTitle : title }

    private func untitled(_ title: String) -> Bool { title.isEmpty || title == dayTitle }

    private func show(_ text: String) {
        guard text != shown else { return }
        putThere = text
        shown = text
    }

    /// One line of words: Return goes on, a pasted line break becomes a space. Cut to the limit once the change lands,
    /// so the field shows what's kept.
    private func changed(old: String, _ typed: String) {
        let wasPutThere = typed == putThere
        putThere = nil
        guard !wasPutThere else { return }
        let withoutReturn = TypedChange.withoutReturn(from: old, to: typed)
        let oneLine = withoutReturn ?? typed.split(whereSeparator: \.isNewline).joined(separator: " ")
        let fitted = TypedLimit.noteTitle.fitted(oneLine, from: old)
        // Return on a title still untitled renames nothing.
        if !(untitled(fitted) && untitled(title)) { rename(fitted) }
        if fitted != typed { show(fitted) }
        if withoutReturn != nil { returned() }
    }
}
