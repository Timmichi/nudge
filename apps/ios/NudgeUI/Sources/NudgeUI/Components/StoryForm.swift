import SwiftUI

/// Answers on glass, over the story's painting: they wrap onto as many lines as they need, and a picked one is white.
public struct StoryChips<Choice: Hashable>: View {
    let choices: [Choice]
    let title: (Choice) -> String
    let isPicked: (Choice) -> Bool
    let pick: (Choice) -> Void

    public init(
        _ choices: [Choice], title: @escaping (Choice) -> String, isPicked: @escaping (Choice) -> Bool,
        pick: @escaping (Choice) -> Void
    ) {
        self.choices = choices
        self.title = title
        self.isPicked = isPicked
        self.pick = pick
    }

    public var body: some View {
        ChipFlow(spacing: 9) {
            ForEach(choices, id: \.self) { choice in
                let picked = isPicked(choice)
                Button {
                    pick(choice)
                } label: {
                    Text(title(choice)).font(NudgeFont.chip).multilineTextAlignment(.leading)
                        .foregroundStyle(picked ? StoryColor.ink : StoryColor.words)
                        .padding(.vertical, NudgeSpace.s).padding(.horizontal, 17)
                        .frame(minHeight: 44)
                        .storyGlass(in: .rect(cornerRadius: 22), isPicked: picked)
                        .contentShape(.rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: choices.filter(isPicked))
    }
}

/// One answer with a line about it, the full width. White once picked.
public struct StoryRow: View {
    let title: String
    let detail: String
    let isPicked: Bool
    let action: () -> Void

    public init(_ title: String, detail: String, isPicked: Bool, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.isPicked = isPicked
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(NudgeFont.rowTitle)
                Text(detail).font(NudgeFont.reply).opacity(0.8)
            }
            .foregroundStyle(isPicked ? StoryColor.ink : StoryColor.words)
            .multilineTextAlignment(.leading)
            .padding(.vertical, NudgeSpace.m).padding(.horizontal, NudgeSpace.xl)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .storyGlass(in: .rect(cornerRadius: 24), isPicked: isPicked)
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isPicked)
    }
}

/// A quieter choice under the story's main button, or beside it: a small glass pill, as wide as its words.
public struct StoryQuietButton: View {
    let title: String
    let systemImage: String?
    let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.s) {
                if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
                Text(title).multilineTextAlignment(.center)
            }
            .font(NudgeFont.chip).foregroundStyle(StoryColor.words)
            .padding(.vertical, NudgeSpace.s).padding(.horizontal, NudgeSpace.xl)
            .frame(minHeight: 44)
            .storyGlass(in: .rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

extension View {
    /// The story's glass, the same at dawn whatever mode the phone is in: it bends the painting behind it and lights up
    /// under a finger. White once it's `isPicked`.
    public func storyGlass(in shape: some InsettableShape, isPicked: Bool = false) -> some View {
        background(isPicked ? StoryColor.card : StoryColor.glass, in: shape)
            .glassEffect(isPicked ? .identity : .clear.interactive(), in: shape)
            .overlay { shape.strokeBorder(StoryColor.glassEdge).opacity(isPicked ? 0 : 1).allowsHitTesting(false) }
            .environment(\.colorScheme, .dark)
    }

    /// Round something to type in; a white edge while you do.
    public func storyField(isFocused: Bool) -> some View {
        font(NudgeFont.reply).foregroundStyle(StoryColor.words).tint(StoryColor.words)
            .padding(.vertical, 15).padding(.horizontal, 18)
            // Behind, so the glass's dark look doesn't reach the keyboard.
            .background { Color.clear.storyGlass(in: .rect(cornerRadius: 22)) }
            .overlay { if isFocused { RoundedRectangle(cornerRadius: 22).strokeBorder(StoryColor.card, lineWidth: 2) } }
    }
}

extension Text {
    /// The pale words in an empty `storyField`.
    public static func storyPrompt(_ words: String) -> Text { Text(words).foregroundStyle(StoryColor.wordsSoft) }
}

/// The gallery's and the snapshot's.
struct StoryFormStates: View {
    @State private var picked: Set = ["Know what to say"]

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            StoryChips(
                ["Get closer to my closest friends", "Know what to say", "Something else"], title: { $0 },
                isPicked: picked.contains
            ) { picked.formSymmetricDifference([$0]) }
            StoryRow("Get closer", detail: "More ideas, more often", isPicked: true) {}
            StoryRow("Not drift apart", detail: "A light hello now and then", isPicked: false) {}
            // Words, as a picture can't draw a live text field.
            Text.storyPrompt("First name").frame(maxWidth: .infinity, alignment: .leading).storyField(isFocused: false)
            Text("Leo").frame(maxWidth: .infinity, alignment: .leading).storyField(isFocused: true)
            StoryQuietButton("Is there someone you miss?") {}
        }
        .padding(NudgeSpace.xl)
        .background(StoryColor.ink, in: .rect(cornerRadius: NudgeRadius.card))
    }
}

#Preview("Story answers and fields") { StoryFormStates().padding() }
