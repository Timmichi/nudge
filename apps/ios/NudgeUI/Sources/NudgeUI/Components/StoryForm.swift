import SwiftUI

/// One answer in the setup: a white card like Today's, with a tick to pick it or an arrow that leads on.
public struct StoryRow: View {
    public enum End: Equatable {
        case tick(Bool)
        case arrow
    }

    let title: String
    let detail: String?
    let systemImage: String?
    let end: End
    let action: () -> Void

    public init(
        _ title: String, detail: String? = nil, systemImage: String? = nil, end: End, action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.end = end
        self.action = action
    }

    private var isPicked: Bool { end == .tick(true) }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                if let systemImage {
                    Image(systemName: systemImage).foregroundStyle(NudgeColor.inkSoft).frame(width: 26)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                    if let detail { Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                switch end {
                case .tick(let isOn):
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(isOn ? NudgeColor.maroonFill : NudgeColor.quiet)
                        .contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
                case .arrow:
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(NudgeColor.inkSoft)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.s)
            .frame(minHeight: 54)
            .storyCard(edge: isPicked ? NudgeColor.maroonFill : NudgeColor.cardEdge, width: isPicked ? 1.5 : 1)
        }
        .buttonStyle(StoryPress())
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isPicked)
    }
}

/// Small answers side by side, on as many lines as they need.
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
        ChipFlow(spacing: NudgeSpace.s) {
            ForEach(choices, id: \.self) { choice in
                let picked = isPicked(choice)
                Button {
                    pick(choice)
                } label: {
                    Text(title(choice)).font(NudgeFont.chip).multilineTextAlignment(.leading)
                        .foregroundStyle(NudgeColor.ink)
                        .padding(.vertical, NudgeSpace.s).padding(.horizontal, NudgeSpace.l)
                        .frame(minHeight: 44)
                        .storyCard(edge: picked ? NudgeColor.maroonFill : NudgeColor.cardEdge, width: picked ? 1.5 : 1)
                }
                .buttonStyle(StoryPress())
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: choices.filter(isPicked))
    }
}

struct StoryPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(NudgeMotion.settle, value: configuration.isPressed)
    }
}

extension View {
    /// The setup's white card.
    public func storyCard(edge: Color = NudgeColor.cardEdge, width: CGFloat = 1) -> some View {
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.row)
        return background(NudgeColor.paper, in: shape)
            .overlay { shape.strokeBorder(edge, lineWidth: width).allowsHitTesting(false) }
            .shadow(color: NudgeColor.cardShadow, radius: 10, y: 4)
            .contentShape(shape)
    }

    /// Round something to type in; a darker edge while you do.
    public func storyField(isFocused: Bool) -> some View {
        font(NudgeFont.reply).foregroundStyle(NudgeColor.ink).tint(NudgeColor.maroonFill)
            .padding(NudgeSpace.l)
            .storyCard(edge: isFocused ? NudgeColor.inkSoft : NudgeColor.cardEdge, width: isFocused ? 1.5 : 1)
    }
}

extension Text {
    /// The pale words in an empty `storyField`.
    public static func storyPrompt(_ words: String) -> Text { Text(words).foregroundStyle(NudgeColor.inkSoft) }
}

/// The gallery's and the snapshot's.
struct StoryFormStates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            StoryRow("Know what to say", end: .tick(true)) {}
            StoryRow("Get closer", detail: "More ideas, more often", end: .tick(false)) {}
            StoryRow(
                "Choose from Contacts", detail: "Only the one you pick.", systemImage: "person.crop.circle", end: .arrow
            ) {}
            StoryChips(["Tomorrow", "Friday", "Later or not sure"], title: { $0 }, isPicked: { $0 == "Friday" }) { _ in
            }
            // Words, as a picture can't draw a live text field.
            Text.storyPrompt("First name").frame(maxWidth: .infinity, alignment: .leading).storyField(isFocused: false)
            Text("Leo").frame(maxWidth: .infinity, alignment: .leading).storyField(isFocused: true)
        }
        .padding(NudgeSpace.xl)
        .background { NudgeSky() }
    }
}

#Preview("Setup answers") { StoryFormStates().padding() }
