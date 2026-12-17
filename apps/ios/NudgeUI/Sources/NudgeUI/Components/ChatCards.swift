import SwiftUI

/// A card Nudge proposes in the chat (frames `Tell/review`, `Tell/one-thing` and `Tell/news · note and reminder`):
/// what it is and for whom on top ("New promise · Noah") with the AI tag, the card's fields, then its one button. Nothing
/// is saved until that tap (spec 010, decision 1). The fields are the same as making it by hand: a promise's are
/// `ChatPromiseFields`, a note line's `ChatNoteFields`, and a reminder's the reminder card's own.
public struct ChatCard<Fields: View, Footer: View>: View {
    let eyebrow: String
    let fromAI: Bool
    let fields: Fields
    let footer: Footer

    /// - Parameters:
    ///   - eyebrow: what it is, then who it's for ("New promise · Noah", "New note line · Sam").
    ///   - fromAI: false for the app's own card (the consent question): no AI tag.
    ///   - footer: the card's main button ("Promise it", "Add to notes"), and a quiet link under it when there is one.
    public init(
        eyebrow: String, fromAI: Bool = true, @ViewBuilder fields: () -> Fields, @ViewBuilder footer: () -> Footer
    ) {
        self.eyebrow = eyebrow
        self.fromAI = fromAI
        self.fields = fields()
        self.footer = footer()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.s) {
                Text(eyebrow).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
                Spacer(minLength: 0)
                if fromAI { AITag() }
            }
            .accessibilityElement(children: .combine)
            fields
            VStack(spacing: NudgeSpace.s) { footer }.padding(.top, NudgeSpace.xs)
        }
        .padding(NudgeSpace.l)
        .background(NudgeColor.field, in: RoundedRectangle(cornerRadius: NudgeRadius.card))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.cardEdge))
    }
}

/// A part of a promise card Nudge filled in, for the taps the card hands back, what it still needs, and what a change
/// just touched.
public enum ChatPromisePart: Hashable, Sendable {
    case what, details, friends, day, time, countsAs, reminder
}

/// A promise card's fields in the chat: What, then who, the day, the time, Counts as and the reminder in one group,
/// then the details when there are any. Each is the value Nudge filled in, already worded ("Fri, Dec 18", "7:00 PM");
/// a part Nudge couldn't tell shows its question with "Needed", and the screen keeps Promise it off until it's said or
/// picked (spec 010, item 6). A part a message just changed glows for a moment (item 5).
public struct ChatPromiseFields: View {
    let what: String?
    let details: String
    let who: String
    let whoNeeded: Bool
    let day: String?
    let time: String?
    let countsAs: CountsAs
    let reminder: String?
    let changed: Set<ChatPromisePart>
    let tap: (ChatPromisePart) -> Void

    /// - Parameters:
    ///   - what: the promise's words; nil when Nudge needs them.
    ///   - who: the friends on it ("Noah", "Noah and Sam"), "Just you", or the question for a name that isn't one of
    ///     your friends ("Who is Lily?").
    ///   - whoNeeded: `who` is that question: it shows as needed.
    ///   - day: the day, worded; nil when Nudge needs it.
    ///   - time: the time, worded; nil for none.
    ///   - reminder: when the reminder pings ("6:00 PM"); nil for none, and the row doesn't show.
    ///   - changed: the parts the last message changed, lit.
    ///   - tap: a row was tapped, to change it by hand.
    public init(
        what: String?, details: String, who: String, whoNeeded: Bool = false, day: String?, time: String?,
        countsAs: CountsAs,
        reminder: String?, changed: Set<ChatPromisePart> = [], tap: @escaping (ChatPromisePart) -> Void
    ) {
        self.what = what
        self.details = details
        self.who = who
        self.whoNeeded = whoNeeded
        self.day = day
        self.time = time
        self.countsAs = countsAs
        self.reminder = reminder
        self.changed = changed
        self.tap = tap
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            row(.what) {
                NudgeField("What") {
                    Text(what ?? "What will you do?").foregroundStyle(what == nil ? NudgeColor.quiet : NudgeColor.ink)
                }
                .overlay(alignment: .topTrailing) {
                    if what == nil { neededWord.padding(NudgeSheetSpace.insideField) }
                }
            }
            FieldGroup {
                row(.friends) {
                    FieldRow(systemImage: "person", value: who, trailing: .link(whoNeeded ? "Needed" : "Change"))
                }
                row(.day) {
                    FieldRow(
                        systemImage: "calendar", value: day ?? "Which day?",
                        trailing: .link(day == nil ? "Needed" : "Change"))
                }
                row(.time) {
                    FieldRow(
                        systemImage: "clock", value: time ?? "Add a time",
                        trailing: .link(time == nil ? "Optional" : "Change"))
                }
                row(.countsAs) {
                    FieldRow(systemImage: countsAs.systemImage, label: "Counts as", value: countsAs.title)
                }
                if let reminder {
                    row(.reminder) { FieldRow(systemImage: "bell", label: "Remind me", value: reminder) }
                }
            }
            if !details.isEmpty {
                row(.details) { NudgeField("Details") { Text(details) } }
            }
        }
    }

    private var neededWord: some View {
        Text("Needed").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
    }

    private func row(_ part: ChatPromisePart, @ViewBuilder _ content: () -> some View) -> some View {
        Button {
            tap(part)
        } label: {
            // What and Details are boxes of their own, so the wash keeps to their rounded corners; the group's rows
            // are clipped by the group.
            content().chatChanged(
                changed.contains(part), corner: [.what, .details].contains(part) ? NudgeRadius.field : 0)
        }
        .buttonStyle(.plain)
    }
}

/// A note line's fields in the chat (frame `Tell/news · note and reminder`): the line, and where it goes.
public struct ChatNoteFields: View {
    let line: String
    let friend: String?

    /// - Parameter friend: the friend it's tagged to; nil for the day's note alone.
    public init(line: String, friend: String?) {
        self.line = line
        self.friend = friend
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            NudgeField("Line") { Text(line) }
            Text(friend.map { "Goes in today's note, tagged \($0)" } ?? "Goes in today's note")
                .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
    }
}

/// A card once it's saved: it shrinks to one line, with a green check and what it became ("Promised · Dinner with
/// Noah · Fri 7:00 PM", spec 010, item 1).
public struct ChatCardSaved: View {
    let words: String

    public init(_ words: String) { self.words = words }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "checkmark.circle.fill").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.doneInk)
                .accessibilityHidden(true)
            Text(words).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NudgeSpace.l).frame(minHeight: 50)
        .background(NudgeColor.field, in: RoundedRectangle(cornerRadius: NudgeRadius.card))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.cardEdge))
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A part of a card a message just changed: washed in the open row's maroon tint while `lit`. The screen lights it
    /// and puts it out a moment later; it fades both ways. `corner`: the part's own rounded corners, which the wash keeps
    /// inside.
    public func chatChanged(_ lit: Bool, corner: CGFloat = 0) -> some View {
        modifier(ChatChanged(lit: lit, corner: corner))
    }
}

private struct ChatChanged: ViewModifier {
    let lit: Bool
    let corner: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: corner).fill(NudgeColor.openRow).opacity(lit ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: lit)
    }
}

/// Every state of the chat's cards, for previews, the gallery and the snapshot tests.
public struct ChatCardsStates: View {
    /// The promise cards, or the note card and the saved lines: the snapshot takes them apart to keep each picture
    /// under the repo's 200 KB.
    public enum Part: Sendable { case promises, notes }
    let parts: Set<Part>

    public init(_ parts: Set<Part> = [.promises, .notes]) { self.parts = parts }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            if parts.contains(.promises) {
                ChatCard(eyebrow: "New promise · Noah") {
                    ChatPromiseFields(
                        what: "Dinner with Noah", details: "", who: "Noah", day: "Fri, Dec 18", time: "7:00 PM",
                        countsAs: .meetUp, reminder: "Fri 6:00 PM", changed: [.what, .day]
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}
                }
                ChatCard(eyebrow: "New promise · Noah") {
                    ChatPromiseFields(
                        what: "Call Noah", details: "Ask about the new job.", who: "Noah", day: nil, time: nil,
                        countsAs: .call, reminder: nil
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}.disabled(true)
                }
            }
            if parts.contains(.notes) {
                ChatCard(eyebrow: "New note line · Sam") {
                    ChatNoteFields(line: "His 10K is on Dec 6", friend: "Sam")
                } footer: {
                    NudgeButton("Add to notes", systemImage: "checkmark") {}
                }
                ChatCardSaved("Promised · Dinner with Noah · Fri 7:00 PM")
                ChatCardSaved("Added to today's note · His 10K is on Dec 6")
            }
        }
    }
}

#Preview("Chat cards") {
    ScrollView { ChatCardsStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Chat cards, dark") {
    ScrollView { ChatCardsStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
