import SwiftUI

/// The one question after a new reminder about a friend is saved (frames `Today · also promise`, `Today · promise
/// instead`, Tim, 2026-12-22): it takes the place of the make chips above the action bar until it's answered.
public struct PromiseAskCard: View {
    public struct Choice: Identifiable {
        public let title: String
        /// The maroon one.
        let isMain: Bool
        let action: () -> Void
        public var id: String { title }

        public init(_ title: String, isMain: Bool = false, action: @escaping () -> Void) {
            self.title = title
            self.isMain = isMain
            self.action = action
        }
    }

    let title: String
    let choices: [Choice]
    /// The ×; nil when a choice already says no.
    let onClose: (() -> Void)?

    public init(_ title: String, choices: [Choice], onClose: (() -> Void)? = nil) {
        self.title = title
        self.choices = choices
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                Text(title)
                    .font(NudgeFont.display(17, relativeTo: .headline))
                    .foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(NudgeColor.inkSoft)
                            .frame(width: 20, height: 20)
                            // 44 to tap, without growing the card.
                            .contentShape(Rectangle().inset(by: -12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Not now")
                }
            }
            // One row of equal pills; one under the other when the words don't fit (large text). None: only the words.
            if !choices.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NudgeSpace.s) { pills }
                    VStack(spacing: NudgeSpace.s) { pills }
                }
            }
        }
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
        .nudgeChromeGlass(in: RoundedRectangle(cornerRadius: NudgeRadius.card), onSoftPage: false, interactive: false)
        .accessibilityElement(children: .contain)
    }

    private var pills: some View {
        ForEach(choices) { choice in
            Button(action: choice.action) {
                Text(choice.title)
                    .font(NudgeFont.body(15, .semibold, relativeTo: .subheadline))
                    .foregroundStyle(choice.isMain ? .white : NudgeColor.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, NudgeSpace.s).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(choice.isMain ? NudgeColor.maroonFill : NudgeColor.ink.opacity(0.07), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Both questions, one with a long name, and one at a large text size, for the gallery and the snapshot test.
public struct PromiseAskStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            also("Sam")
            PromiseAskCard(
                "Make this a promise instead?",
                choices: [.init("Keep as reminder") {}, .init("Promise it", isMain: true) {}])
            also("Maximiliana-Alexandrina")
            also("Sam").dynamicTypeSize(.accessibility3)
        }
    }

    private func also(_ name: String) -> some View {
        PromiseAskCard(
            "Also promise to give it to \(name)?",
            choices: [.init("Today", isMain: true) {}, .init("Tomorrow") {}, .init("Pick a day") {}], onClose: {})
    }
}

#Preview("Promise it?") {
    PromiseAskStates().padding().nudgeSky()
}

#Preview("Promise it?, dark") {
    PromiseAskStates().padding().nudgeSky().preferredColorScheme(.dark)
}

#Preview("Only words") {
    VStack(spacing: NudgeSpace.l) {
        PromiseAskCard("Stuck? Ask me here.", choices: [])
        PromiseAskCard("Hold the bubble, then drag it onto an action. This one's only practice.", choices: [])
    }
    .padding().nudgeSky()
}

/// The promise a question would make, faint in the sky, over the same one once promised.
public struct AskingBubbleStates: View {
    /// Only the faint one, so its snapshot stays small.
    let onlyAsking: Bool

    public init(onlyAsking: Bool = false) { self.onlyAsking = onlyAsking }

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            BubbleView(Self.jersey(asking: true))
            if !onlyAsking { BubbleView(Self.jersey(asking: false)) }
        }
    }

    private static func jersey(asking: Bool) -> Bubble {
        var bubble = Bubble(
            id: "jersey", kind: .promise, eyebrow: "Promise", title: "Give Sam the jersey", stars: 40,
            person: .init(name: "Sam"))
        bubble.asking = asking
        return bubble
    }
}
