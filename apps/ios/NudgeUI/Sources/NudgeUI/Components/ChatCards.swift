import SwiftUI

/// A card Nudge proposes in the chat (frames `Tell/review`, `Tell/one-thing` and `Tell/news · note and reminder`):
/// what it is and for whom on top ("New promise · Noah") with the AI tag, the card's fields, then its one button. Nothing
/// is saved until that tap (spec 010, decision 1). The fields are the same as making it by hand: a promise's are
/// `ChatPromiseFields`, a note line's `ChatNoteFields`, and a reminder's the reminder card's own.
///
/// Once saved the card keeps its height: only the button's row turns into the saved line, in the same space ("✓
/// Promised · Dinner with Noah · Fri 7:00 PM"), so nothing above or below it moves (spec 010, item 1).
public struct ChatCard<Fields: View, Footer: View>: View {
    let eyebrow: String
    let fromAI: Bool
    let saved: String?
    let fields: Fields
    let footer: Footer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - eyebrow: what it is, then who it's for ("New promise · Noah", "New note line · Sam").
    ///   - fromAI: false for the app's own card (the consent question): no AI tag.
    ///   - saved: what it became, once saved ("Promised · Dinner with Noah · Fri 7:00 PM"): it takes the footer's place.
    ///   - footer: the card's main button ("Promise it", "Add to notes"), and a quiet link under it when there is one.
    public init(
        eyebrow: String, fromAI: Bool = true, saved: String? = nil, @ViewBuilder fields: () -> Fields,
        @ViewBuilder footer: () -> Footer
    ) {
        self.eyebrow = eyebrow
        self.fromAI = fromAI
        self.saved = saved
        self.fields = fields()
        self.footer = footer()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            HStack(alignment: typeSize.isAccessibilitySize ? .firstTextBaseline : .center, spacing: NudgeSpace.s) {
                Text(eyebrow).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                Spacer(minLength: 0)
                if fromAI { AITag() }
            }
            .accessibilityElement(children: .combine)
            fields
            // The footer stays laid out under the saved line, so the card keeps its height.
            VStack(spacing: NudgeSpace.s) { footer }.padding(.top, NudgeSpace.xs)
                .opacity(saved == nil ? 1 : 0)
                .allowsHitTesting(saved == nil)
                .accessibilityHidden(saved != nil)
                .overlay(alignment: .top) {
                    if let saved { SavedLine(words: saved).padding(.top, NudgeSpace.xs).transition(.opacity) }
                }
        }
        .animation(reduceMotion ? nil : NudgeMotion.settle, value: saved)
        .padding(NudgeSpace.l)
        .background(NudgeColor.field, in: RoundedRectangle(cornerRadius: NudgeRadius.card))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.cardEdge))
    }
}

/// A part of a promise card Nudge filled in, for the taps the card hands back, what it still needs, and what a change
/// just touched.
public enum ChatPromisePart: Hashable, Sendable {
    case what, details, friends, day, time, repeats, countsAs, reminder
}

/// A promise card's fields in the chat: What, then who, the day, Time of day with its reminder, how it repeats when it
/// does, Counts as and Details in one group. Each is the value Nudge filled in, already worded ("Fri, Dec 18", "7:00 PM");
/// a part Nudge couldn't tell shows its question with "Needed", and the screen keeps Promise it off until it's said or
/// picked (spec 010, item 6). A part a message just changed glows for a moment (item 5).
///
/// Every row is always there at one height, filled or empty, and long words end in "…", so the card never changes size
/// while you change it, but for Counts as, whose tiles open inside it (spec 010, "Changing a card by hand"): empty
/// details read "Add details", quiet, with "Optional". The part being changed at the bottom of the chat is pink until
/// it's kept or put back.
/// At the accessibility text sizes the words wrap instead, and the card is as tall as they need.
public struct ChatPromiseFields: View {
    let what: String?
    let details: String
    let who: String
    let whoNeeded: Bool
    let day: String?
    let time: TimeOfDayRow.Picked?
    let passed: Set<DayPart>
    let repeats: String?
    let repeatsNeeded: Bool
    let countsAs: CountsAs
    let reminder: ReminderLine
    let changed: Set<ChatPromisePart>
    let guessed: Set<ChatPromisePart>
    let editing: ChatPromisePart?
    let pickPart: (DayPart) -> Void
    let countsAsOpen: Bool
    let pickCountsAs: (CountsAs) -> Void
    let saved: Bool
    let tap: (ChatPromisePart) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - what: the promise's words; nil when Nudge needs them.
    ///   - details: the details; empty for none ("Add details").
    ///   - who: the friends on it ("Noah", "Noah & Sam"), or the question for a name that isn't one of
    ///     your friends ("Who is Lily?") or for nobody picked ("Who's it for?").
    ///   - whoNeeded: `who` is a question: it shows as needed.
    ///   - day: the day, worded; nil when Nudge needs it.
    ///   - time: the part of the day or the exact time picked; nil for neither.
    ///   - passed: the parts of today that are over, which can't be picked.
    ///   - repeats: how it repeats ("Every Tue", "Never" once it's taken off), or the question when Nudge can't tell
    ///     ("Repeats?"); nil for a card that doesn't repeat, which has no row for it.
    ///   - repeatsNeeded: `repeats` is a question: it shows as needed.
    ///   - countsAs: the kind.
    ///   - reminder: when it reminds you. The chat can't change a promise's reminder yet, so its line has no Change.
    ///   - changed: the parts the last change touched, lit for a moment.
    ///   - editing: the part being changed at the bottom of the chat, pink until kept or put back.
    ///   - guessed: the day or time that is Nudge's guess ("this weekend"), in its chip with a "?" until you pick it.
    ///   - pickPart: Morning, Afternoon or Evening was tapped, the picked one too. "Pick a time" is a tap on `.time`.
    ///   - countsAsOpen: Counts as shows its tiles under its row, inside the card (spec 022, point 2).
    ///   - pickCountsAs: a tile was tapped; picking is the change.
    ///   - saved: the card is saved: the Change links fade, empty details say "No details", and nothing
    ///     can be tapped.
    ///   - tap: a row was tapped, to change it by hand.
    public init(
        what: String?, details: String, who: String, whoNeeded: Bool = false, day: String?,
        time: TimeOfDayRow.Picked?, passed: Set<DayPart> = [], repeats: String? = nil, repeatsNeeded: Bool = false,
        countsAs: CountsAs, reminder: ReminderLine, changed: Set<ChatPromisePart> = [],
        editing: ChatPromisePart? = nil, guessed: Set<ChatPromisePart> = [],
        pickPart: @escaping (DayPart) -> Void = { _ in }, countsAsOpen: Bool = false,
        pickCountsAs: @escaping (CountsAs) -> Void = { _ in }, saved: Bool = false,
        tap: @escaping (ChatPromisePart) -> Void
    ) {
        self.what = what
        self.details = details
        self.who = who
        self.whoNeeded = whoNeeded
        self.day = day
        self.time = time
        self.passed = passed
        self.repeats = repeats
        self.repeatsNeeded = repeatsNeeded
        self.countsAs = countsAs
        self.reminder = reminder
        self.changed = changed
        self.editing = editing
        self.guessed = guessed
        self.pickPart = pickPart
        self.countsAsOpen = countsAsOpen
        self.pickCountsAs = pickCountsAs
        self.saved = saved
        self.tap = tap
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            row(.what) {
                let large = typeSize.isAccessibilitySize
                NudgeField("What") {
                    Text(what ?? "What will you do?").foregroundStyle(what == nil ? NudgeColor.quiet : NudgeColor.ink)
                        .lineLimit(large ? nil : 1)
                    if what == nil, large { neededWord }
                }
                .overlay(alignment: .topTrailing) {
                    if what == nil, !large { neededWord.padding(NudgeSheetSpace.insideField) }
                }
            }
            FieldGroup {
                row(.friends) {
                    field { saved in
                        FieldRow(
                            systemImage: "person", value: who, trailing: link(whoNeeded ? "Needed" : "Change", saved),
                            oneLine: true)
                    }
                }
                row(.day) {
                    field { saved in
                        FieldRow(
                            systemImage: "calendar", value: day ?? "Which day?",
                            trailing: link(day == nil ? "Needed" : "Change", saved), oneLine: true,
                            guess: guess(.day, set: day != nil, saved))
                    }
                }
                TimeOfDayRow(
                    picked: time, passed: passed, reminder: reminder, guessed: guessed.contains(.time) && !saved,
                    locked: saved, pick: pickPart, pickTime: { tap(.time) }, change: nil
                )
                .chatChanged(lit(.time) || lit(.reminder))
                if let repeats {
                    ChatRepeatsRow(
                        repeats, needed: repeatsNeeded, changed: changed.contains(.repeats),
                        editing: editing == .repeats, saved: saved
                    ) { tap(.repeats) }
                }
                countsAsRow
                row(.details) {
                    field { saved in
                        FieldRow(
                            systemImage: "text.alignleft",
                            value: noDetails ? (saved ? "No details" : "Add details") : Self.oneLine(details),
                            trailing: link(noDetails ? "Optional" : "Change", saved), oneLine: true, empty: noDetails)
                    }
                }
            }
        }
    }

    private var noDetails: Bool { !Self.hasDetails(details) }

    /// Details that are only spaces or line breaks count as none (from /code-review).
    public static func hasDetails(_ details: String) -> Bool {
        !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Details as their row shows them: on one line, so the row ends in "…" when there's more.
    static func oneLine(_ details: String) -> String {
        details.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private var countsAsRow: some View {
        VStack(spacing: 0) {
            row(.countsAs) {
                field { saved in
                    FieldRow(
                        systemImage: countsAs.systemImage, label: "Counts as", value: countsAs.title,
                        trailing: countsAsOpen && !saved ? .done : link("Change", saved), oneLine: true)
                }
            }
            if countsAsOpen, !saved {
                WhatYouDid(picked: countsAs, planned: true, pick: pickCountsAs)
                    .padding(NudgeSpace.m)
                    .transition(.opacity)
            }
        }
        // Where the chat scrolls to when the card is too tall to show whole. Only one card's tiles are open at a time.
        .background(alignment: .top) {
            if countsAsOpen { Color.clear.frame(height: 1).id(ChatPromisePart.countsAs) }
        }
    }

    private var neededWord: some View {
        Text("Needed").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
    }

    /// The day in its guess chip while it's Nudge's guess; never on a saved card (Tim, 2026-12-20).
    private func guess(_ part: ChatPromisePart, set: Bool, _ saved: Bool) -> FieldRow.Guess {
        guard guessed.contains(part), set, !saved else { return .none }
        return editing == part ? .checking : .guessed
    }

    /// What a row says on its right: nothing once the card is saved.
    private func link(_ words: String, _ saved: Bool) -> FieldRow.Trailing { saved ? .none : .link(words) }

    private func field(_ make: @escaping (_ saved: Bool) -> FieldRow) -> some View {
        ChatRowField(saved: saved, make: make)
    }

    /// Pink while it's being changed, or for a moment after a change.
    private func lit(_ part: ChatPromisePart) -> Bool { editing == part || changed.contains(part) }

    private func row(_ part: ChatPromisePart, @ViewBuilder _ content: () -> some View) -> some View {
        // What is a box of its own, so the wash keeps to its rounded corners; the group's rows are clipped by the group.
        ChatRowButton(
            lit: lit(part), editing: editing == part, saved: saved, corner: part == .what ? NudgeRadius.field : 0,
            tap: { tap(part) }, content: content)
    }
}

/// How a promise or a reminder in the chat repeats (`specs/016-repeats`, rule 10): one row, the same on both cards. A
/// long repeat ends in "…", so the card never changes size.
public struct ChatRepeatsRow: View {
    let words: String
    let needed: Bool
    let changed: Bool
    let editing: Bool
    let saved: Bool
    let tap: () -> Void

    /// - Parameters:
    ///   - words: how it repeats ("Every Tue"), or the question when Nudge can't tell ("Repeats?").
    ///   - needed: `words` is a question: it shows as needed.
    ///   - changed: just changed: it glows.
    ///   - editing: being changed by hand: pink until it's kept or put back.
    ///   - saved: the card is saved: the link is gone and a tap does nothing.
    public init(
        _ words: String, needed: Bool = false, changed: Bool = false, editing: Bool = false, saved: Bool = false,
        tap: @escaping () -> Void
    ) {
        self.words = words
        self.needed = needed
        self.changed = changed
        self.editing = editing
        self.saved = saved
        self.tap = tap
    }

    public var body: some View {
        ChatRowButton(lit: editing || changed, editing: editing, saved: saved, tap: tap) {
            ChatRowField(saved: saved) { saved in
                FieldRow(
                    systemImage: "repeat", label: needed ? nil : "Repeats", value: words,
                    trailing: saved ? .none : .link(needed ? "Needed" : "Change"), oneLine: true, labelStays: true)
            }
        }
    }
}

/// A row as it is, or once saved. At the accessibility text sizes its link can have a line of its own, so there a saved
/// row sits in the middle of the room it had before.
private struct ChatRowField: View {
    let saved: Bool
    let make: (_ saved: Bool) -> FieldRow
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if saved, typeSize.isAccessibilitySize {
            make(false).hidden().overlay { make(true) }
        } else {
            make(saved)
        }
    }
}

/// A row of a chat card you tap to change by hand: pink while `lit`, and not a button once the card is saved.
private struct ChatRowButton<Content: View>: View {
    let lit: Bool
    let editing: Bool
    let saved: Bool
    var corner: CGFloat = 0
    let tap: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button {
            if !saved { tap() }
        } label: {
            content.chatChanged(lit, corner: corner)
        }
        .buttonStyle(.plain)
        // Not `disabled`, which would fade the saved card's words. VoiceOver and Switch Control can still activate a
        // button that takes no touches, so the action checks too, and a saved row isn't read as a button (from
        // /code-review and the Claude review).
        .allowsHitTesting(!saved)
        .accessibilityRemoveTraits(saved ? .isButton : [])
        .accessibilityAddTraits(editing ? .isSelected : [])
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

/// The line a card's button becomes once it's saved: a green check and what it became, in the button's place.
struct SavedLine: View {
    let words: String

    var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "checkmark.circle.fill").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.doneInk)
                .accessibilityHidden(true)
            // Two lines still fit in the button's height.
            Text(words).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}

/// Feedback once it's sent, as one line with a green check ("Feedback sent", spec 010, item 10). A card Nudge proposed
/// keeps its height once saved instead (`ChatCard`'s `saved`).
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
    /// A promise card; one with long words; one with Counts as open; the waiting card and the note card; the saved
    /// ones; or a promise that repeats, one repeat too long for its row, and then waiting and saved: the snapshot takes
    /// them apart to keep each picture under the repo's 200 KB.
    public enum Part: Sendable { case promises, long, countsAs, notes, saved, repeats, repeatsLong, repeatsAfter }
    let parts: Set<Part>

    public init(
        _ parts: Set<Part> = [.promises, .long, .countsAs, .notes, .saved, .repeats, .repeatsLong, .repeatsAfter]
    ) {
        self.parts = parts
    }

    /// A promise that repeats (`specs/016-repeats`, rule 10).
    private func repeating(
        _ repeats: String, needed: Bool = false, editing: ChatPromisePart? = nil, saved: String? = nil
    ) -> some View {
        ChatCard(eyebrow: "New promise · June", saved: saved) {
            ChatPromiseFields(
                what: "Gym with June", details: "", who: "June", day: "Tue, Dec 29", time: .time("6 PM"),
                repeats: repeats, repeatsNeeded: needed, countsAs: .meetUp,
                reminder: ReminderLine("Reminds you at 5 PM", isOn: true, canChange: false), editing: editing,
                saved: saved != nil
            ) { _ in }
        } footer: {
            NudgeButton("Promise it", systemImage: "checkmark") {}.disabled(needed)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            if parts.contains(.promises) {
                // Everything said; the day just picked by hand glows.
                ChatCard(eyebrow: "New promise · Noah") {
                    ChatPromiseFields(
                        what: "Dinner with Noah", details: "Ask about his new job.\nBring the Lisbon photos",
                        who: "Noah", day: "Fri, Dec 18", time: .part(.evening), countsAs: .meetUp,
                        reminder: ReminderLine("Reminds you at 5 PM", isOn: true, canChange: false),
                        changed: [.day]
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}
                }
            }
            if parts.contains(.long) {
                // No details, quietly, at the same height. A reminder a week before too, on two lines. The words are
                // being changed.
                ChatCard(eyebrow: "New promise · Noah") {
                    ChatPromiseFields(
                        what: "Dinner with Noah at Lucia's on the corner of 5th", details: "", who: "Noah",
                        day: "Wed, Jan 6", time: .time("7 PM"), countsAs: .meetUp,
                        reminder: ReminderLine(
                            "Reminds you Wed, Dec 30 at 9 AM, and at 6 PM on the day", isOn: true, canChange: false),
                        editing: .what
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}
                }
            }
            if parts.contains(.countsAs) {
                // Counts as is open: its tiles are in the card, under its row.
                ChatCard(eyebrow: "New promise · Noah") {
                    ChatPromiseFields(
                        what: "Dinner with Noah", details: "", who: "Noah", day: "Fri, Dec 18", time: .time("7 PM"),
                        countsAs: .meetUp,
                        reminder: ReminderLine("Reminds you at 6 PM", isOn: true, canChange: false), countsAsOpen: true
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}
                }
            }
            if parts.contains(.notes) {
                // Nudge needs the day; the day is being picked.
                ChatCard(eyebrow: "New promise · Noah") {
                    ChatPromiseFields(
                        what: "Call Noah", details: "", who: "Noah", day: nil, time: nil, countsAs: .call,
                        reminder: ReminderLine("No reminder", isOn: false, canChange: false), editing: .day
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}.disabled(true)
                }
                ChatCard(eyebrow: "New note line · Sam") {
                    ChatNoteFields(line: "His 10K is on Dec 6", friend: "Sam")
                } footer: {
                    NudgeButton("Add to notes", systemImage: "checkmark") {}
                }
            }
            if parts.contains(.saved) {
                // Saved: the card keeps its height; the button's row is the saved line and the links are gone.
                ChatCard(eyebrow: "New promise · Noah", saved: "Promised · Dinner with Noah · Fri 7:00 PM") {
                    ChatPromiseFields(
                        what: "Dinner with Noah", details: "", who: "Noah", day: "Fri, Dec 18", time: .time("7 PM"),
                        countsAs: .meetUp,
                        reminder: ReminderLine("Reminds you at 6 PM", isOn: true, canChange: false), saved: true
                    ) { _ in }
                } footer: {
                    NudgeButton("Promise it", systemImage: "checkmark") {}
                }
                ChatCardSaved("Feedback sent")
            }
            if parts.contains(.repeats) {
                repeating("Every Tue")
            }
            if parts.contains(.repeatsLong) {
                // Too long for its row, and being changed.
                repeating("Every 2 weeks on Mon, Wed, Fri", editing: .repeats)
            }
            if parts.contains(.repeatsAfter) {
                // Nudge can't tell how often; then saved.
                repeating("Repeats?", needed: true)
                repeating("Every Tue", saved: "Promised · Gym with June · Every Tue")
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
