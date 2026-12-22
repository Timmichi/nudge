import SwiftUI

/// Where a day starts in the chat's history (spec 010, "History"; board frame 4): "YESTERDAY" between two hairlines,
/// and under the first divider of a new day, the quiet line that says Nudge starts fresh.
public struct ChatDayDivider: View {
    let title: String
    let fresh: Bool

    /// The quiet line under a new day's divider.
    public static let freshLine = "Nudge starts fresh each day. It still has what you saved and What Nudge knows."

    /// - Parameters:
    ///   - title: "Today", "Yesterday", "Mon, Dec 21"; shown in capitals.
    ///   - fresh: today's divider, with the line under it.
    public init(_ title: String, fresh: Bool = false) {
        self.title = title
        self.fresh = fresh
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.xs) {
            HStack(spacing: NudgeSpace.m) {
                hairline
                Text(title).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).fixedSize()
                hairline
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isHeader)
            if fresh {
                Text(Self.freshLine).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, NudgeSpace.l)
            }
        }
        .padding(.vertical, NudgeSpace.s)
        .frame(maxWidth: .infinity)
    }

    private var hairline: some View { Rectangle().fill(NudgeColor.line).frame(height: 1) }
}

/// A card from an earlier day, shrunk to the one line that says what happened (spec 010, "History"; board frame 4):
/// "Promised · Dinner with Priya · Sat 26, 7 PM", or "Not saved · Reminder · Get Priya a card". A saved one opens what it
/// made; a "Not saved" one puts its words back in the box.
public struct ChatCardLine: View {
    let saved: Bool
    let status: String
    let words: String
    let when: String
    let action: () -> Void

    /// - Parameters:
    ///   - saved: it was saved: its status in maroon with a tick. False: quiet.
    ///   - status: "Promised", "Reminder set", "Added to today's note", or "Not saved".
    ///   - words: what it was: "Dinner with Priya", "Reminder · Get Priya a card". Long ones shorten, never `when`.
    ///   - when: its day and time, "Sat 26, 7 PM"; empty when it has none.
    public init(
        saved: Bool, status: String = "Not saved", words: String, when: String = "", action: @escaping () -> Void
    ) {
        self.saved = saved
        self.status = status
        self.words = words
        self.when = when
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                Image(systemName: saved ? "checkmark" : "nosign")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(saved ? NudgeColor.maroon : NudgeColor.inkSoft)
                    .frame(width: 34, height: 34)
                    .background(saved ? NudgeColor.openRow : NudgeColor.field, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(status).font(NudgeFont.body(13, .bold, relativeTo: .footnote))
                        .foregroundStyle(saved ? NudgeColor.maroon : NudgeColor.inkSoft)
                    HStack(spacing: 0) {
                        Text(words)
                        if !when.isEmpty { Text(verbatim: " · \(when)").layoutPriority(1) }
                    }
                    .font(NudgeFont.body(15, .semibold, relativeTo: .body))
                    .foregroundStyle(saved ? NudgeColor.ink : NudgeColor.inkSoft).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            .padding(.horizontal, NudgeSpace.l).frame(minHeight: 60)
            .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.card))
            .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.cardEdge))
            .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.card))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(status), \(words)" + (when.isEmpty ? "" : " · \(when)"))
        .accessibilityHint(saved ? "Opens it" : "Puts its words back in the box")
    }
}

/// "⌃ Earlier" at the top of the chat after you send, while the days before are out of sight (spec 010, "After you
/// send"). Tapping it shows them.
public struct EarlierPill: View {
    let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.up").font(.system(size: 11, weight: .bold))
                Text("Earlier").font(NudgeFont.body(14, .semibold, relativeTo: .subheadline))
            }
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.horizontal, 14).frame(minHeight: 32)
            .background(NudgeColor.field, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityHint("Shows the chat before this")
    }
}

/// The light open's suggestions (spec 010, item 11, "The light open"): three chips in one row above the box that
/// scrolls sideways, on glass over Today. Tapping one fills the box; it doesn't send.
public struct SuggestionRow: View {
    let suggestions: [String]
    let pick: (String) -> Void
    /// Off only for the snapshot test, which can't draw a scroll view.
    var scrolls = true

    public init(_ suggestions: [String], pick: @escaping (String) -> Void) {
        self.suggestions = suggestions
        self.pick = pick
    }

    init(_ suggestions: [String], scrolls: Bool) {
        self.init(suggestions) { _ in }
        self.scrolls = scrolls
    }

    public var body: some View {
        if scrolls {
            ScrollView(.horizontal) { row.padding(.horizontal, NudgeChrome.keyboardInset) }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
        } else {
            // Cut at the edge, as the scroll view would show it, without widening what holds it.
            Color.clear.frame(height: 40)
                .overlay(alignment: .leading) { row.padding(.horizontal, NudgeChrome.keyboardInset).fixedSize() }
                .clipped()
        }
    }

    private var row: some View {
        HStack(spacing: NudgeSpace.s) {
            ForEach(suggestions, id: \.self) { words in
                Button {
                    pick(words)
                } label: {
                    Text(words).font(NudgeFont.body(15, .semibold, relativeTo: .subheadline))
                        .foregroundStyle(NudgeColor.ink).lineLimit(1)
                        .padding(.horizontal, NudgeSpace.l).frame(minHeight: 40)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .nudgeChromeGlass(in: Capsule(), onSoftPage: false)
                .accessibilityHint("Puts these words in the box")
                .accessibilityIdentifier("suggestion")
            }
        }
    }
}

/// Every piece of the chat's history and its light open, for previews, the gallery and the snapshot tests (board
/// "Exploring · chat that feels like an agent", frames 1, 2 and 4).
public struct ChatHistoryStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            EarlierPill {}
            ChatDayDivider("Yesterday")
            ChatCardLine(saved: true, status: "Promised", words: "Dinner with Priya", when: "Sat 26, 7 PM") {}
            ChatCardLine(saved: false, words: "Reminder · Get Priya a card") {}
            ChatCardLine(
                saved: true, status: "Promised", words: "Dinner at the new ramen place on 24th with Noah",
                when: "Sat 26, 7 PM"
            ) {}
            ChatDayDivider("Today", fresh: true)
            SuggestionRow(
                ["Ideas for Sam", "Dinner with Priya Friday at 7", "Remind me to call Mom Sunday"], scrolls: false)
        }
    }
}

#Preview("Chat history") {
    ScrollView { ChatHistoryStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.paper)
}

#Preview("Chat history, dark") {
    ScrollView { ChatHistoryStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.paper)
        .preferredColorScheme(.dark)
}
