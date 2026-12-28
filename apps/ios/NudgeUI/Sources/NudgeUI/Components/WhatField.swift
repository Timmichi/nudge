import SwiftUI

/// What a promise is, typed on its card (spec F4, "What"; board "Round 11", title limit): at most 40 characters,
/// counted as a person would (an emoji is one), with a quiet "9 left" from 30 on. Anything longer belongs in Details.
/// If the words name a friend already on the chip, a quiet "Remove the name" offers to take it out in one tap; the name
/// is never removed by itself.
public struct WhatField: View {
    @Binding var text: String
    let names: [String]
    let placeholder: String
    let trailing: AnyView?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The most characters What can have, as the server checks it.
    public nonisolated static let limit = 40
    /// The counter shows from this many characters on.
    nonisolated static let counterFrom = 30

    /// - Parameters:
    ///   - names: the first names of the friends on the chip ("Sam", "Mary Jane"), as they'd be typed.
    public init(text: Binding<String>, names: [String] = [], placeholder: String = "What will you do?") {
        self.init(text: text, names: names, placeholder: placeholder, trailing: nil)
    }

    /// With something on the right of the card, centred on it (a rhythm nudge's dice, frame `Sheet/rhythm-nudge`). The
    /// words stop short of it rather than run underneath.
    public init(
        text: Binding<String>, names: [String] = [], placeholder: String = "What will you do?",
        @ViewBuilder trailing: () -> some View
    ) {
        self.init(text: text, names: names, placeholder: placeholder, trailing: AnyView(trailing()))
    }

    private init(text: Binding<String>, names: [String], placeholder: String, trailing: AnyView?) {
        _text = text
        self.names = names
        self.placeholder = placeholder
        self.trailing = trailing
    }

    public var body: some View {
        // Beside the words, or under them at the accessibility text sizes, where beside them it would leave the
        // title only a few letters.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NudgeSpace.s))
            : AnyLayout(HStackLayout(spacing: NudgeSpace.s))
        layout {
            words
            if let trailing { trailing }
        }
        .padding(NudgeSpace.m)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.line))
        .animation(NudgeMotion.settle, value: Self.namesFound(in: text, names: names))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            HStack {
                Text("What").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Spacer()
                if let counter = Self.counter(for: text) {
                    Text(counter).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                        .accessibilityLabel("\(max(0, Self.limit - text.count)) characters left")
                }
            }
            TextField("What", text: $text, prompt: Text(placeholder).foregroundStyle(NudgeColor.quiet))
                .font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                .onChange(of: text, initial: true) { _, typed in
                    let fitted = Self.fitted(typed)
                    if fitted != typed { text = fitted }
                }
            if Self.namesFound(in: text, names: names) {
                RemoveTheName { text = Self.removingNames(names, from: text) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "9 left" from 30 characters on, nil before.
    public nonisolated static func counter(for text: String) -> String? {
        text.count >= counterFrom ? "\(max(0, limit - text.count)) left" : nil
    }

    /// The words cut to the limit, so typing or pasting past it stops there. The server also refuses more than 160
    /// code points (40 family emoji are 280), so those are cut too.
    public nonisolated static func fitted(_ text: String) -> String {
        var fitted = text.count > limit ? String(text.prefix(limit)) : text
        while fitted.unicodeScalars.count > 160 { fitted.removeLast() }
        return fitted
    }

    /// Whether any of the friends' first names is in the words, as whole words, ignoring capitals.
    public nonisolated static func namesFound(in text: String, names: [String]) -> Bool {
        names.contains { name in
            guard let pattern = namePattern(name) else { return false }
            return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// The words without the friends' first names: "Basketball with Sam" is "Basketball", "Bring Noah some soup" is
    /// "Bring some soup", "Sam's birthday" is "Birthday", "Dinner at Sam's" is "Dinner". A "with", "for", "to", "at",
    /// "from", "and" or "&" just before a name goes with it, and so does a "'s" after it.
    public nonisolated static func removingNames(_ names: [String], from text: String) -> String {
        var result = text
        // Longest first, so "Mary Jane" goes whole before "Mary" is looked for.
        for name in names.sorted(by: { $0.count > $1.count }) {
            guard let pattern = namePattern(name) else { continue }
            result = result.replacingOccurrences(
                of: #"(?:\b(?:with|for|to|at|from|and)\s+|&\s*)?"# + pattern + #"(?:['’]s\b)?"#, with: "",
                options: [.regularExpression, .caseInsensitive])
        }
        result = result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        // "Sam's birthday" is "Birthday".
        if let first = result.first, let original = text.first, original.isUppercase, first.isLowercase {
            result = first.uppercased() + result.dropFirst()
        }
        return result
    }

    /// A first name ("Mary Jane") as whole words.
    private nonisolated static func namePattern(_ name: String) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace).map {
            NSRegularExpression.escapedPattern(for: String($0))
        }
        return words.isEmpty ? nil : #"\b"# + words.joined(separator: #"\s+"#) + #"\b"#
    }
}

/// "Remove the name", under What or a sheet's title when the words name a friend already on the chip, and in a chat
/// card's who tray when the words still name a friend taken off.
public struct RemoveTheName: View {
    let remove: () -> Void

    public init(remove: @escaping () -> Void) { self.remove = remove }

    public var body: some View {
        Button(action: remove) {
            Label("Remove the name", systemImage: "xmark.circle")
                .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                // Drawn as a line of words; the tap area is the full 44.
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -NudgeSpace.s)
    }
}

/// Every state of the What field, for previews and the gallery.
struct WhatFieldStates: View {
    @State private var empty = ""
    @State private var short = "Basketball at the park"
    @State private var nearLimit = "Basketball at the park after wo"
    @State private var full = "Basketball at the park after work, 6 PM"
    @State private var named = "Basketball with Sam"

    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            WhatField(text: $empty)
            WhatField(text: $short)
            WhatField(text: $nearLimit)
            WhatField(text: $full)
            WhatField(text: $named, names: ["Sam", "Priya"])
            // With something on its right, as a rhythm nudge's dice; the long title stops short of it.
            WhatField(text: $full) {
                Chip(systemImage: "dice", text: "3", label: "Try another idea, 3 left")
            }
        }
    }
}

#Preview("What field") {
    WhatFieldStates().padding(NudgeSpace.page).background(NudgeColor.background)
}

#Preview("What field, dark") {
    WhatFieldStates().padding(NudgeSpace.page).background(NudgeColor.background).preferredColorScheme(.dark)
}
