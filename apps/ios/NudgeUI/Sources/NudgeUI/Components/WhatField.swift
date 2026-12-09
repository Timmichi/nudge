import SwiftUI

/// What a promise is, typed on its card (spec F4, "What"; board "Round 11", title limit): at most 40 characters,
/// counted as a person would (an emoji is one), with a quiet "9 left" from 30 on. Anything longer belongs in Details.
/// If the words name a friend already on the chip, a quiet "Remove the name" offers to take it out in one tap; the name
/// is never removed by itself.
public struct WhatField: View {
    @Binding var text: String
    let names: [String]
    let placeholder: String

    /// The most characters What can have, as the server checks it.
    public static let limit = 40
    /// The counter shows from this many characters on.
    static let counterFrom = 30

    /// - Parameters:
    ///   - names: the names of the friends on the chip ("Sam Lee"); their first names are looked for in the words.
    public init(text: Binding<String>, names: [String] = [], placeholder: String = "What will you do?") {
        _text = text
        self.names = names
        self.placeholder = placeholder
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            HStack {
                Text("What").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Spacer()
                if let counter = Self.counter(for: text) {
                    Text(counter).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                        .accessibilityLabel("\(Self.limit - text.count) characters left")
                }
            }
            TextField("What", text: $text, prompt: Text(placeholder).foregroundStyle(NudgeColor.quiet))
                .font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                .onChange(of: text) { _, typed in
                    let fitted = Self.fitted(typed)
                    if fitted != typed { text = fitted }
                }
            if Self.namesFound(in: text, names: names) {
                Button {
                    text = Self.removingNames(names, from: text)
                } label: {
                    Label("Remove the name", systemImage: "xmark.circle")
                        .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                        // Drawn as a line of words; the tap area is the full 44.
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -NudgeSpace.s)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSpace.m)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.line))
        .animation(NudgeMotion.settle, value: Self.namesFound(in: text, names: names))
    }

    /// "9 left" from 30 characters on, nil before.
    public static func counter(for text: String) -> String? {
        text.count >= counterFrom ? "\(limit - text.count) left" : nil
    }

    /// The words cut to the limit, so typing or pasting past it stops there.
    public static func fitted(_ text: String) -> String {
        text.count > limit ? String(text.prefix(limit)) : text
    }

    /// Whether any of the friends' first names is in the words, as a whole word, ignoring capitals.
    public static func namesFound(in text: String, names: [String]) -> Bool {
        names.contains { name in
            guard let pattern = namePattern(name) else { return false }
            return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// The words without the friends' first names: "Basketball with Sam" is "Basketball", "Bring Noah some soup" is
    /// "Bring some soup". A "with", "for", "to", "and" or "&" just before a name goes with it, and so does a "'s"
    /// after it.
    public static func removingNames(_ names: [String], from text: String) -> String {
        var result = text
        for name in names {
            guard let pattern = namePattern(name) else { continue }
            result = result.replacingOccurrences(
                of: #"(?:\b(?:with|for|to|and)\s+|&\s*)?"# + pattern, with: "",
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

    /// A name's first word as a whole word, with an optional "'s".
    private static func namePattern(_ name: String) -> String? {
        guard let first = name.split(separator: " ").first else { return nil }
        return #"\b"# + NSRegularExpression.escapedPattern(for: String(first)) + #"(?:['’]s)?\b"#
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
            WhatField(text: $named, names: ["Sam Lee", "Priya Shah"])
        }
    }
}

#Preview("What field") {
    WhatFieldStates().padding(NudgeSpace.page).background(NudgeColor.background)
}

#Preview("What field, dark") {
    WhatFieldStates().padding(NudgeSpace.page).background(NudgeColor.background).preferredColorScheme(.dark)
}
