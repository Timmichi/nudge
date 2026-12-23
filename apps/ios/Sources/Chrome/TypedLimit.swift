import NudgeUI
import SwiftUI

/// The most a typed field takes, as the server checks it: the length JavaScript counts (UTF-16 units, so an emoji
/// takes two or more). Typing or pasting stops there, and a quiet "9 left" shows as it gets close, as on a promise's
/// What. Without it the field took more than the server keeps, and Save failed or greyed out with no reason (text-field
/// sweep, 2026-12-22).
struct TypedLimit: Equatable {
    let most: Int
    /// "9 left" shows from this many on.
    let counterFrom: Int

    /// A promise's Details and "We caught up"'s note (`Details` in the promises routes).
    static let details = TypedLimit(most: 2000, counterFrom: 1900)
    /// A promise's Place.
    static let place = TypedLimit(most: 200, counterFrom: 180)
    /// A friend's first, middle or last name.
    static let name = TypedLimit(most: 60, counterFrom: 50)
    /// A note's title.
    static let noteTitle = TypedLimit(most: 100, counterFrom: 90)

    /// `text` cut to the limit, at a whole character.
    func fitted(_ text: String) -> String {
        guard text.utf16.count > most else { return text }
        var units = 0
        var end = text.startIndex
        for index in text.indices {
            units += text[index].utf16.count
            guard units <= most else { break }
            end = text.index(after: index)
        }
        return String(text[..<end])
    }

    /// `typed` within the limit after a change from `old`: what was added is cut, wherever the cursor is, so typing in
    /// the middle of a full field never eats its last words.
    func fitted(_ typed: String, from old: String) -> String {
        guard typed.utf16.count > most, old.utf16.count <= most else { return fitted(typed) }
        let change = TypedChange(from: old, to: typed)
        let room = TypedLimit(most: most - change.before.utf16.count - change.after.utf16.count, counterFrom: 0)
        return change.before + room.fitted(change.added) + change.after
    }

    /// How many are left, once the counter shows; nil before.
    func left(_ text: String) -> Int? {
        let count = text.utf16.count
        return count >= counterFrom ? max(0, most - count) : nil
    }
}

/// What one change to a field added, and the words on either side of it.
struct TypedChange {
    let before: String
    let added: String
    let after: String

    init(from old: String, to typed: String) {
        before = String(zip(old, typed).prefix { $0 == $1 }.map(\.1))
        let rest = typed.dropFirst(before.count)
        let same = zip(old.dropFirst(before.count).reversed(), rest.reversed()).prefix { $0 == $1 }.count
        added = String(rest.dropLast(same))
        after = String(rest.suffix(same))
    }

    /// The text without the line break when the change was the Return key: a break at the end of what was added, with at
    /// most a few letters more (typed fast, or autocorrect swapping the last word). Nil for anything else, as a paste
    /// with a break inside it. Line breaks already there stay.
    static func withoutReturn(from old: String, to typed: String) -> String? {
        let change = TypedChange(from: old, to: typed)
        guard change.added.last?.isNewline == true, change.added.filter(\.isNewline).count == 1,
            typed.count - old.count <= 3
        else { return nil }
        return change.before + change.added.dropLast() + change.after
    }
}

extension View {
    /// Keeps `text` within `limit`. Cut once the change lands, not in the binding, so the field redraws with what's
    /// kept (set in the binding, a field being typed in keeps showing the extra letters).
    func limited(_ text: Binding<String>, to limit: TypedLimit) -> some View {
        onChange(of: text.wrappedValue, initial: true) { old, typed in
            let fitted = limit.fitted(typed, from: old)
            if fitted != typed { text.wrappedValue = fitted }
        }
    }
}

/// "9 left" in the caption font, ink soft, under a field close to its limit; nothing before.
struct LimitCounter: View {
    let text: String
    let limit: TypedLimit

    var body: some View {
        if let left = limit.left(text) {
            Text("\(left) left").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                .accessibilityLabel("\(left) characters left")
        }
    }
}
