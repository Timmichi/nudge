import SwiftUI

/// One answer in a list of answers, with a line under it ("Close friends · About 15"): white, or navy with a check when
/// chosen (Sheet/add-friend · how close). In dark the chosen one is plum, like the today card.
public struct ChoiceCard: View {
    let title: String
    let subtitle: String?
    let selected: Bool
    let action: () -> Void

    public init(_ title: String, subtitle: String? = nil, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NudgeFont.textStrong)
                        .foregroundStyle(selected ? Color.white : NudgeColor.ink)
                    if let subtitle {
                        Text(subtitle).font(NudgeFont.body(12, .semibold, relativeTo: .caption))
                            .foregroundStyle(selected ? Color.white.opacity(0.7) : NudgeColor.inkSoft)
                    }
                }
                Spacer(minLength: NudgeSpace.s)
                if selected {
                    Image(systemName: "checkmark").font(NudgeFont.label).foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
            .background(selected ? NudgeColor.night : NudgeColor.paper, in: .rect(cornerRadius: NudgeRadius.field))
            .overlay(
                RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(selected ? .clear : NudgeColor.line)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A short answer in a grid of answers ("Every 2 weeks"): a white pill, navy when chosen (Friend/rhythm).
public struct ChoicePill: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    public init(_ title: String, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title).font(NudgeFont.textStrong).foregroundStyle(selected ? Color.white : NudgeColor.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? NudgeColor.night : NudgeColor.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? .clear : NudgeColor.line))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One of the orders over a list ("Who needs you", "A to Z"): navy when it's the one shown, glass otherwise.
public struct FilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    public init(_ title: String, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title).font(NudgeFont.body(13, .bold, relativeTo: .footnote))
                .foregroundStyle(selected ? Color.white : NudgeColor.ink)
                .padding(.horizontal, 13).frame(minHeight: 33)
                .background {
                    if selected { Capsule().fill(NudgeColor.night) }
                }
                .nudgeGlass(.chip, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The search field at the top of a list.
public struct SearchField: View {
    let prompt: String
    @Binding var text: String

    public init(_ prompt: String, text: Binding<String>) {
        self.prompt = prompt
        self._text = text
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
            TextField(prompt, text: $text).font(NudgeFont.body(16, .regular, relativeTo: .body))
                .foregroundStyle(NudgeColor.ink).autocorrectionDisabled().submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(NudgeColor.quiet)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 44)
        .background(NudgeColor.field, in: Capsule())
    }
}

#Preview("Choices") {
    @Previewable @State var search = ""
    VStack(spacing: NudgeSpace.s) {
        SearchField("Search friends", text: $search)
        HStack {
            FilterChip("Who needs you", selected: true) {}
            FilterChip("A to Z", selected: false) {}
        }
        ChoiceCard("Inner circle", subtitle: "Your closest few, about 5", selected: false) {}
        ChoiceCard("Close friends", subtitle: "About 15", selected: true) {}
        HStack {
            ChoicePill("Every week", selected: false) {}
            ChoicePill("Every 2 weeks", selected: true) {}
        }
    }
    .padding()
    .background(NudgeColor.background)
}
