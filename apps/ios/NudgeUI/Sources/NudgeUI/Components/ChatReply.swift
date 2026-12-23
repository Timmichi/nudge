import SwiftUI

/// What Nudge looked at, above its reply (spec 010, "What Nudge looked at"): "Looked at your notes about Noah", which
/// opens the friend's notes, or "Checked your Saturday", which opens in place to show what the app found there. The
/// server writes these from what it really sent or checked, never the model.
public struct LookedLine: View {
    let text: String
    let details: [String]
    let open: (() -> Void)?
    @State private var shown: Bool

    /// - Parameters:
    ///   - details: what was found ("Sat, Dec 26: nothing else planned"): the line opens in place to show them. Empty
    ///     for a notes line.
    ///   - open: a notes line's tap (the friend's page); nil for a day line, which opens in place.
    ///   - startsOpen: a day line drawn open, for the gallery and snapshots.
    public init(_ text: String, details: [String] = [], startsOpen: Bool = false, open: (() -> Void)? = nil) {
        self.text = text
        self.details = details
        self.open = open
        _shown = State(initialValue: startsOpen)
    }

    private var opensInPlace: Bool { open == nil && !details.isEmpty }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Button {
                if let open {
                    open()
                } else if opensInPlace {
                    withAnimation(NudgeMotion.settle) { shown.toggle() }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: opensInPlace ? "calendar.badge.checkmark" : "note.text")
                        .font(.system(size: 14, weight: .medium)).frame(width: 18)
                    Text(text).font(NudgeFont.link).lineLimit(1)
                    if open != nil || opensInPlace {
                        Image(systemName: opensInPlace ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .rotationEffect(.degrees(opensInPlace && shown ? 180 : 0))
                    }
                }
                .foregroundStyle(NudgeColor.inkSoft)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(open == nil && !opensInPlace)
            .accessibilityValue(opensInPlace ? (shown ? "Open" : "Closed") : "")
            if shown {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(details, id: \.self) { Text($0) }
                }
                .font(NudgeFont.body(14, .regular, relativeTo: .subheadline)).foregroundStyle(NudgeColor.inkSoft)
                .padding(.leading, NudgeSpace.m)
                .overlay(alignment: .leading) { Rectangle().fill(NudgeColor.line).frame(width: 2) }
                .padding(.leading, NudgeSpace.xs)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Under a talk reply: the AI tag, the days of the notes it used, and quiet Copy and Retry (spec 010, "Copy and
/// Retry"). Retry shows only on the newest talk reply while none of its cards is saved.
public struct ReplyFooter: View {
    let notes: [String]
    let copy: () -> Void
    let retry: (() -> Void)?
    @State private var copied = false

    /// - Parameters:
    ///   - notes: the days of the notes the reply used ("Mon, Dec 21").
    ///   - retry: asks again for the same message; nil hides it.
    public init(notes: [String] = [], copy: @escaping () -> Void, retry: (() -> Void)? = nil) {
        self.notes = notes
        self.copy = copy
        self.retry = retry
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            AITag()
            ForEach(notes, id: \.self) { NoteDayChip(day: $0) }
            icon(copied ? "checkmark" : "doc.on.doc", label: copied ? "Copied" : "Copy") {
                copy()
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            }
            if let retry { icon("arrow.clockwise", label: "Retry", action: retry) }
        }
    }

    private func icon(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 15, weight: .medium)).foregroundStyle(NudgeColor.inkSoft)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 36, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Every state of Nudge's replies, for previews, the gallery and the snapshot tests (board "Exploring · chat that feels
/// like an agent", frames 2 and 3): a reply from Noah's notes with a list, Copy and Retry; one being typed out; the day
/// Nudge checked, open; and a long message of yours.
public struct ChatReplyStates: View {
    public enum Part: Sendable { case reply, typing }
    let parts: Set<Part>

    public init(_ parts: Set<Part> = [.reply, .typing]) { self.parts = parts }

    static let board = """
        That's a big move. March is about 10 weeks away, so there's time to plan something good.

        Two ideas from your notes:
        - **Ramen on 24th** You wrote on Nov 28 that Noah keeps asking to go back.
        - **A day at Point Reyes** Noah said in October that he's never seen the lighthouse.

        Want to plan one of these?
        """

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            if parts.contains(.reply) {
                YouSaid("Noah's leaving for Indonesia in March, we should do something before")
                NudgeSaid(
                    Self.board, looked: [LookedLine("Looked at your notes about Noah") {}],
                    actions: .init(copy: {}, retry: {}))
            }
            if parts.contains(.typing) {
                YouSaid(
                    "let's do dinner Saturday at 7, somewhere he hasn't been yet, and remind me the day before "
                        + "to book a table because that place fills up fast on weekends")
                NudgeSaid(
                    "Saturday's open. Here's a plan for Noah.",
                    looked: [
                        LookedLine(
                            "Checked your Saturday",
                            details: ["Sat, Dec 26: nothing else planned", "Nothing with Noah since Dec 5"],
                            startsOpen: true)
                    ], shown: 3, actions: .init(copy: {}))
                NudgeSaid("Here's a plan for Noah.")
            }
        }
    }
}

#Preview("Chat replies") {
    ScrollView { ChatReplyStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.paper)
}

#Preview("Chat replies, dark") {
    ScrollView { ChatReplyStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.paper)
        .preferredColorScheme(.dark)
}
