import SwiftUI

/// The buttons under a card Nudge offers while talking (talk first; board `Chat/talk · the offer` and `· not now`): the
/// card's save ("Promise it") and a quiet Not now beside it. Not now turns them into a quiet "Not saved" line with the
/// save as a link, at the same height, so the card keeps its size; the link still saves while the chat is open. Once
/// saved, the card's saved line takes their place (`ChatCard`'s `saved`). At the accessibility text sizes each gets its
/// own line.
public struct ChatOfferButtons: View {
    let save: String
    let systemImage: String
    let notNow: Bool
    let canSave: Bool
    let saving: Bool
    let onSave: () -> Void
    let onNotNow: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    /// - Parameters:
    ///   - save: the card's save, as on a card asked for ("Promise it", "Add to notes").
    ///   - notNow: Not now was tapped: "Not saved", with the save as a link.
    ///   - canSave: false while the card still needs something (a day, who someone is).
    ///   - saving: the save is on its way: the button spins and Not now waits.
    public init(
        _ save: String, systemImage: String = "checkmark", notNow: Bool, canSave: Bool = true, saving: Bool = false,
        onSave: @escaping () -> Void, onNotNow: @escaping () -> Void
    ) {
        self.save = save
        self.systemImage = systemImage
        self.notNow = notNow
        self.canSave = canSave
        self.saving = saving
        self.onSave = onSave
        self.onNotNow = onNotNow
    }

    public var body: some View {
        if !notNow {
            buttons
        } else if textSize.isAccessibilitySize {
            buttons.hidden().overlay(alignment: .leading) {
                VStack(alignment: .leading, spacing: NudgeSpace.s) { notSaved }
            }
        } else {
            HStack(spacing: NudgeSpace.s) { notSaved }.frame(minHeight: 50)
        }
    }

    private var buttons: some View {
        let large = textSize.isAccessibilitySize
        let layout =
            large ? AnyLayout(VStackLayout(spacing: NudgeSpace.s)) : AnyLayout(HStackLayout(spacing: NudgeSpace.s))
        return layout {
            NudgeButton(save, systemImage: systemImage, isLoading: saving, action: onSave).disabled(!canSave)
            NudgeButton("Not now", kind: .soft, action: onNotNow).fixedSize(horizontal: !large, vertical: false)
                .disabled(saving)
        }
    }

    @ViewBuilder private var notSaved: some View {
        Text("Not saved").font(NudgeFont.buttonQuiet).foregroundStyle(NudgeColor.inkSoft)
        Spacer(minLength: 0)
        Button(save, action: onSave).font(NudgeFont.body(14, .bold, relativeTo: .body))
            .foregroundStyle(NudgeColor.maroon).buttonStyle(.plain).disabled(!canSave || saving)
    }
}

/// A card's buttons, and why its save didn't go through ("You already promised this. To make another, tap Promise it
/// again."): the words take the buttons' place, with the save as a link beside them as after Not now, so the card keeps
/// its size. A card Nudge offered keeps its Not now there too. The buttons stay laid out under the words.
public struct ChatSaveRow<Buttons: View>: View {
    let problem: String?
    let save: String
    let canSave: Bool
    let onSave: () -> Void
    let onNotNow: (() -> Void)?
    let buttons: Buttons
    @Environment(\.dynamicTypeSize) private var textSize

    /// - Parameters:
    ///   - problem: why the save didn't go through, nil while there's nothing to say.
    ///   - save: the card's save ("Promise it"), shown as the link.
    ///   - canSave: false while the card needs something, or a part of it is open.
    ///   - onNotNow: Not now, for a card Nudge offered that isn't turned down yet; nil shows no Not now.
    public init(
        problem: String?, save: String, canSave: Bool = true, onSave: @escaping () -> Void,
        onNotNow: (() -> Void)? = nil, @ViewBuilder buttons: () -> Buttons
    ) {
        self.problem = problem
        self.save = save
        self.canSave = canSave
        self.onSave = onSave
        self.onNotNow = onNotNow
        self.buttons = buttons()
    }

    public var body: some View {
        // At the largest text sizes the words don't fit beside the links: they get their own lines, and the card grows.
        if let problem, textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                words(problem)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NudgeSpace.m) { links }
                    VStack(alignment: .leading, spacing: 0) { links }
                }
            }
        } else {
            buttons.opacity(problem == nil ? 1 : 0).allowsHitTesting(problem == nil).accessibilityHidden(problem != nil)
                .overlay {
                    if let problem {
                        HStack(spacing: NudgeSpace.m) {
                            // Fits at the usual text size; larger text shrinks a little rather than being cut.
                            words(problem).minimumScaleFactor(0.7)
                            links
                        }
                    }
                }
        }
    }

    private func words(_ problem: String) -> some View {
        Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var links: some View {
        if let onNotNow {
            link("Not now", NudgeFont.body(14, .medium, relativeTo: .body), action: onNotNow)
                .foregroundStyle(NudgeColor.inkSoft)
        }
        link(save, NudgeFont.body(14, .bold, relativeTo: .body), action: onSave)
            .foregroundStyle(NudgeColor.maroon).disabled(!canSave)
    }

    private func link(_ words: String, _ font: Font, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(words).font(font).fixedSize().frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The day of a note Nudge's reply used ("Mon, Dec 21"), as a small glass chip under the reply (talk first).
struct NoteDayChip: View {
    let day: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "note.text").font(NudgeFont.body(11, .bold, relativeTo: .caption2))
                .accessibilityHidden(true)
            Text(day).font(NudgeFont.body(12, .bold, relativeTo: .caption)).lineLimit(1)
        }
        .foregroundStyle(NudgeColor.inkSoft)
        .padding(.leading, 8).padding(.trailing, 10).frame(height: 24)
        .background(NudgeColor.paper.opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(NudgeColor.paper, lineWidth: 1))
    }
}

/// Every state of talking with Nudge, for previews, the gallery and the snapshot tests (board row "talk first, save when
/// you're ready"): a reply from two notes, the offer, promised, and Not now; and a guessed day and time (board
/// "Guessed day marker"), as offered and while its tray is open; and a save that didn't go through, in two lines and one.
public struct ChatTalkStates: View {
    /// The replies and the offer; or the card promised and after Not now: the snapshot takes them apart to keep each
    /// picture under the repo's 200 KB.
    public enum Part: Sendable { case offer, after, guess, guessOpen, problem, problemShort }
    let parts: Set<Part>

    public init(_ parts: Set<Part> = [.offer, .after, .guess, .guessOpen, .problem, .problemShort]) {
        self.parts = parts
    }

    private func card(
        saved: String? = nil, notNow: Bool = false, guessed: Set<ChatPromisePart> = [],
        editing: ChatPromisePart? = nil, problem: String? = nil
    ) -> some View {
        ChatCard(eyebrow: "New promise · Priya", saved: saved) {
            ChatPromiseFields(
                what: "Dinner to celebrate the new job", details: "The Thai place on Valencia", who: "Priya",
                day: "Sat, Dec 26", time: .time("7 PM"), countsAs: .meetUp,
                reminder: ReminderLine("Reminds you at 6 PM", isOn: true, canChange: false),
                editing: editing, guessed: guessed, saved: saved != nil
            ) { _ in }
        } footer: {
            ChatSaveRow(problem: problem, save: "Promise it", onSave: {}, onNotNow: notNow ? nil : {}) {
                ChatOfferButtons("Promise it", notNow: notNow, onSave: {}, onNotNow: {})
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            if parts.contains(.offer) {
                NudgeSaid(
                    "She's vegetarian. You also wrote that she loved the Thai place on Valencia.",
                    notes: ["Mon, Dec 21", "Sat, Nov 14"])
                NudgeSaid("Saturday works, nothing else is on that evening. Make it a promise for Sat?")
                card()
            }
            if parts.contains(.after) {
                card(saved: "Promised · Dinner with Priya · Sat 7:00 PM")
                card(notNow: true)
            }
            if parts.contains(.guess) {
                card(guessed: [.day, .time])
            }
            if parts.contains(.guessOpen) {
                card(guessed: [.day], editing: .day)
            }
            if parts.contains(.problem) {
                card(problem: "You already promised this. To make another, tap Promise it again.")
            }
            if parts.contains(.problemShort) {
                card(problem: "Couldn't save · Try again")
            }
        }
    }
}

#Preview("Talking with Nudge") {
    ScrollView { ChatTalkStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Talking with Nudge, dark") {
    ScrollView { ChatTalkStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
