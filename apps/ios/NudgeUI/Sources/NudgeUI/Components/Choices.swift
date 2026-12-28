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

/// What Save will do, under a sheet's choices, changing as you pick (the rhythm sheet's line, decided 2026-12-13): an
/// icon, a strong line ("Next due Sat Dec 19") and, when there's more to say, a softer one under it ("Still due Mon
/// Dec 21"). The screen gives the words; the server works out the dates.
public struct ResultLine: View {
    let systemImage: String
    let title: String
    let detail: String?

    public init(_ title: String, detail: String? = nil, systemImage: String = "calendar.badge.clock") {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
            Image(systemName: systemImage).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                if let detail { Text(detail).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A short answer in a grid of answers ("Every 2 weeks"): a white pill, navy when chosen (Friend/rhythm). In the
/// check-in (Sheet/check-in · picking) the chosen one also shows a check before its words, and the follow-up answers
/// under a No ("Pick a new day", "Skip") are the compact size, as wide as their words.
public struct ChoicePill: View {
    public enum Size: Sendable {
        /// 44 pt tall, sharing the row's width with the others.
        case regular
        /// 34 pt tall (its tap area still 44), as wide as its words.
        case compact
        /// An answer in the morning check-in: 38 pt tall (its tap area still 44), sharing the row's width. Filled, with
        /// no edge, and ink once picked.
        case answer
    }

    let title: String
    let selected: Bool
    let check: Bool
    let size: Size
    let fill: Color
    let action: () -> Void

    /// - Parameters:
    ///   - check: shows a check before the words while chosen.
    ///   - fill: the chosen pill's colour: night, or maroon on a reminder's ping tray (design A).
    public init(
        _ title: String, selected: Bool, check: Bool = false, size: Size = .regular, fill: Color = NudgeColor.night,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.selected = selected
        self.check = check
        self.size = size
        self.fill = fill
        self.action = action
    }

    private var height: CGFloat {
        switch size {
        case .regular: 44
        case .compact: 34
        case .answer: 38
        }
    }

    private var ink: Color {
        guard selected else { return NudgeColor.ink }
        // Dark words on white in dark.
        return size == .answer ? NudgeColor.paper : .white
    }

    private var background: Color {
        if size == .answer { return selected ? NudgeColor.ink : NudgeColor.answer }
        return selected ? fill : NudgeColor.paper
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if check && selected {
                    Image(systemName: "checkmark").font(NudgeFont.pillDetail.weight(.heavy)).accessibilityHidden(true)
                }
                Text(title).font(size == .compact ? NudgeFont.pill : NudgeFont.textStrong)
                    // A compact pill keeps its words on one line, as wide as they are.
                    .lineLimit(size == .compact ? 1 : nil).fixedSize(horizontal: size == .compact, vertical: false)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, size == .compact ? NudgeSpace.m : size == .answer ? NudgeSpace.s : 0)
            .frame(maxWidth: size == .compact ? nil : .infinity, minHeight: height)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(selected || size == .answer ? .clear : NudgeColor.line))
            // A compact pill is drawn 34 pt tall, an answer 38; the tap area is the full 44.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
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
                .choiceGlass(picked: selected, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    /// A choice on glass (`FilterChip`, the streak and stars page's tiles): navy when it's the picked one, plum in
    /// dark; glass otherwise.
    func choiceGlass(picked: Bool, in shape: some InsettableShape) -> some View {
        background { if picked { shape.fill(NudgeColor.night) } }.nudgeGlass(.chip, in: shape)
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
        HStack {
            ChoicePill("Yes", selected: false, check: true) {}
            ChoicePill("No", selected: true, check: true) {}
        }
        HStack(spacing: 6) {
            ChoicePill("Pick a new day", selected: false, size: .compact) {}
            ChoicePill("Remind me", selected: false, size: .compact) {}
            ChoicePill("Skip", selected: true, size: .compact) {}
        }
        ResultLine("Next due Sat Dec 19")
        ResultLine("Monthly after your next catch-up", detail: "Still due Mon Dec 21")
        ResultLine("No rhythm nudges for Noah", systemImage: "calendar.badge.minus")
        ResultLine("Due Mon Dec 21 · no change")
    }
    .padding()
    .background(NudgeColor.background)
}
