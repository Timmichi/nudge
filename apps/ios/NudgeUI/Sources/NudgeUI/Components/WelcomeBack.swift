import SwiftUI

/// Welcome back (frame `Show up · C · welcome back`, FINAL; specs/007-hold-drop, "What you can do" 3): back in Nudge
/// after Show up now sent you to Messages, a call or Directions, a short sheet asks how it went. The kind's done words
/// ("We talked") are the one main button; "Didn't reach Noah" and "Not yet" sit side by side under it, quiet, and a
/// small line says what a miss means.
public struct WelcomeBackSheet: View {
    let person: Bubble.Person
    let question: String
    let done: String
    let notReached: String
    let foot: String?
    let onDone: () -> Void
    let onNotReached: () -> Void
    let onNotYet: () -> Void

    /// - Parameters:
    ///   - person: the friend it was for, whose face is beside the question.
    ///   - question: "How did it go with Noah?".
    ///   - done: the kind's done words ("We talked", "We texted", "We met up").
    ///   - notReached: "Didn't reach Noah".
    ///   - foot: the line under the buttons ("A missed call doesn't count; the promise stays open today").
    public init(
        person: Bubble.Person, question: String, done: String, notReached: String, foot: String?,
        onDone: @escaping () -> Void, onNotReached: @escaping () -> Void, onNotYet: @escaping () -> Void
    ) {
        self.person = person
        self.question = question
        self.done = done
        self.notReached = notReached
        self.foot = foot
        self.onDone = onDone
        self.onNotReached = onNotReached
        self.onNotYet = onNotYet
    }

    public var body: some View {
        NudgeSheet {
            WelcomeBackQuestion(person: person, question: question)
        } footer: {
            WelcomeBackAnswers(
                done: done, notReached: notReached, foot: foot, onDone: onDone, onNotReached: onNotReached,
                onNotYet: onNotYet)
        }
    }
}

/// The friend's face beside "WELCOME BACK" and the question.
struct WelcomeBackQuestion: View {
    let person: Bubble.Person
    let question: String

    var body: some View {
        HStack(spacing: NudgeSpace.m) {
            FriendFace(name: person.name, photo: person.photo, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome back").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Text(question).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Done as the one main button (maroon: it finishes it for the friend); the two that save nothing quiet, side by side.
struct WelcomeBackAnswers: View {
    let done: String
    let notReached: String
    let foot: String?
    let onDone: () -> Void
    let onNotReached: () -> Void
    let onNotYet: () -> Void

    var body: some View {
        NudgeButton(done, systemImage: "checkmark", action: onDone)
        HalvesOrStacked(spacing: NudgeSheetSpace.buttonGap) {
            NudgeButton(notReached, systemImage: "phone.down", kind: .soft, action: onNotReached)
            NudgeButton("Not yet", systemImage: "clock", kind: .soft, action: onNotYet)
        }
        if let foot {
            Label(foot, systemImage: "arrow.uturn.backward")
                .font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Buttons side by side in equal halves, as drawn; one above the other, full width, when one's words wouldn't fit on
/// one line in half ("Didn't reach Alexandra").
struct HalvesOrStacked: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
        let heights = subviews.map { $0.sizeThatFits(propose(width, subviews)).height }
        let height =
            side(width, subviews)
            ? heights.max() ?? 0 : heights.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let each = propose(bounds.width, subviews)
        var point = bounds.origin
        for subview in subviews {
            let size = subview.sizeThatFits(each)
            subview.place(at: point, proposal: each)
            if side(bounds.width, subviews) {
                point.x += size.width + spacing
            } else {
                point.y += size.height + spacing
            }
        }
    }

    /// Each one's share of `width`: a half (with more, an equal part), or all of it when stacked.
    private func share(_ width: CGFloat, _ count: Int) -> CGFloat {
        (width - spacing * CGFloat(max(count - 1, 0))) / CGFloat(max(count, 1))
    }

    private func side(_ width: CGFloat, _ subviews: Subviews) -> Bool {
        let share = share(width, subviews.count)
        return subviews.allSatisfy { $0.sizeThatFits(.unspecified).width <= share }
    }

    private func propose(_ width: CGFloat, _ subviews: Subviews) -> ProposedViewSize {
        ProposedViewSize(width: side(width, subviews) ? share(width, subviews.count) : width, height: nil)
    }
}

/// Anything to remember (frame `Sheet/welcome-back · anything to remember`, FINAL; specs/007-hold-drop, "What you can
/// do" 4): after "We talked", or a done on a Text, Call or Meet up, one optional line about the friend, then Done or
/// Skip. A small green line on top says what was just done.
public struct RememberSheet: View {
    let did: String
    let question: String
    @Binding var text: String
    let placeholder: String
    let hint: String?
    let problem: String?
    let isSaving: Bool
    let onDone: () -> Void
    let onSkip: () -> Void

    /// - Parameters:
    ///   - did: what was just done ("You talked with Noah").
    ///   - question: "Anything to remember about Noah?".
    ///   - placeholder: what the empty field says ("He has an interview coming up…").
    ///   - hint: a line under the field ("Nudge will bring it back at a good time."), or none.
    ///   - problem: why the line wasn't saved ("Couldn't save that. Try again."), or none.
    ///   - isSaving: the line is on its way: Done waits and the field can't change.
    public init(
        did: String, question: String, text: Binding<String>, placeholder: String, hint: String?, problem: String?,
        isSaving: Bool, onDone: @escaping () -> Void, onSkip: @escaping () -> Void
    ) {
        self.did = did
        self.question = question
        _text = text
        self.placeholder = placeholder
        self.hint = hint
        self.problem = problem
        self.isSaving = isSaving
        self.onDone = onDone
        self.onSkip = onSkip
    }

    public var body: some View {
        NudgeSheet {
            RememberQuestion(did: did, question: question)
            RememberField(text: $text, placeholder: placeholder).disabled(isSaving)
            RememberLines(hint: hint, problem: problem)
        } footer: {
            NudgeButton("Done", isLoading: isSaving, action: onDone)
            NudgeButton("Skip", kind: .quiet, action: onSkip).disabled(isSaving)
        }
        .interactiveDismissDisabled(isSaving)
    }
}

/// "✓ YOU TALKED WITH NOAH" in green, then the question.
struct RememberQuestion: View {
    let did: String
    let question: String

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.eyebrowToTitle) {
            Label {
                Text(did).eyebrow(.page)
            } icon: {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy))
            }
            .foregroundStyle(NudgeColor.doneInk)
            Text(question).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The one line, on white. It wraps rather than scrolling sideways, so a long line stays readable; Return puts the
/// keyboard away.
struct RememberField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        RememberBox {
            TextField(
                "", text: $text, prompt: Text(placeholder).foregroundStyle(NudgeColor.quiet), axis: .vertical
            )
            .lineLimit(1...4)
            .submitLabel(.done)
            .accessibilityLabel(placeholder)
        }
    }
}

/// The field's white box and its words' look.
struct RememberBox<Words: View>: View {
    @ViewBuilder let words: Words

    var body: some View {
        words
            .font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
            .padding(NudgeSheetSpace.insideField)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fieldBox()
    }
}

/// The hint under the field, and why it wasn't saved.
struct RememberLines: View {
    let hint: String?
    let problem: String?

    var body: some View {
        if let hint {
            Text(hint).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
        if let problem {
            Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
        }
    }
}

/// Welcome back and Anything to remember in every state, laid out as on their sheets, for the previews, the Components
/// gallery and the snapshot tests: the call's question, the text's with a name too long for the two answers side by
/// side, and the line empty and not saved. The field is drawn with its words as plain text, as a text field can't be
/// drawn off screen; the sheet previews below have the real one.
public struct WelcomeBackStates: View {
    /// One sheet's states only (the snapshot tests take one picture per sheet); nil, both.
    public enum Part: Sendable { case question, remember }
    let part: Part?

    public init(only part: Part? = nil) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            if part != .remember { question }
            if part != .question { remember }
        }
    }

    @ViewBuilder private var question: some View {
        let noah = Bubble.Person(name: "Noah Kim", shortName: "Noah", photo: SampleFace.named("noah"))
        sheet {
            WelcomeBackQuestion(person: noah, question: "How did it go with Noah?")
        } footer: {
            WelcomeBackAnswers(
                done: "We talked", notReached: "Didn't reach Noah",
                foot: "A missed call doesn't count; the promise stays open today", onDone: {},
                onNotReached: {}, onNotYet: {})
        }
        sheet {
            // A friend with no contact photo (their initials), and a name too long for the answers side by side.
            WelcomeBackQuestion(
                person: .init(name: "Alexandra Shah", shortName: "Alexandra"),
                question: "How did it go with Alexandra?")
        } footer: {
            WelcomeBackAnswers(
                done: "We texted", notReached: "Didn't reach Alexandra", foot: nil, onDone: {}, onNotReached: {},
                onNotYet: {})
        }
    }

    @ViewBuilder private var remember: some View {
        sheet {
            RememberQuestion(did: "You talked with Noah", question: "Anything to remember about Noah?")
            RememberBox { Text("He has an interview coming up…").foregroundStyle(NudgeColor.quiet) }
            RememberLines(hint: "Nudge will bring it back at a good time.", problem: nil)
        } footer: {
            NudgeButton("Done") {}
            NudgeButton("Skip", kind: .quiet) {}
        }
        sheet {
            RememberQuestion(
                did: "You met up with Sam and Priya", question: "Anything to remember about Sam and Priya?")
            RememberBox { Text("Sam's moving to Denver in March") }
            RememberLines(hint: nil, problem: "Couldn't save that. Try again.")
        } footer: {
            NudgeButton("Done") {}
            NudgeButton("Skip", kind: .quiet) {}
        }
    }

    /// The content and buttons with the sheet's own gaps, without the sheet's glass and scrolling.
    private func sheet(@ViewBuilder _ content: () -> some View, @ViewBuilder footer: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.toButtons) {
            VStack(alignment: .leading, spacing: NudgeSheetSpace.between) { content() }
            VStack(spacing: NudgeSheetSpace.buttonGap) { footer() }
        }
    }
}

#Preview("Welcome back") {
    ScrollView { WelcomeBackStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Welcome back · dark") {
    ScrollView { WelcomeBackStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}

/// The two sheets as they open over Today, for the previews and the simulator's screenshots (`-today -welcome-back`,
/// `-today -remember`).
public struct WelcomeBackSample: View {
    let remember: Bool
    @State private var line = ""

    public init(remember: Bool) { self.remember = remember }

    public var body: some View {
        if remember {
            RememberSheet(
                did: "You talked with Noah", question: "Anything to remember about Noah?", text: $line,
                placeholder: "He has an interview coming up…", hint: "Nudge will bring it back at a good time.",
                problem: nil, isSaving: false, onDone: {}, onSkip: {})
        } else {
            WelcomeBackSheet(
                person: .init(name: "Noah Kim", shortName: "Noah", photo: SampleFace.named("noah")),
                question: "How did it go with Noah?", done: "We talked", notReached: "Didn't reach Noah",
                foot: "A missed call doesn't count; the promise stays open today", onDone: {}, onNotReached: {},
                onNotYet: {})
        }
    }
}

#Preview("Welcome back · sheet") {
    Color.clear.nudgeSky().nudgeSheet(isPresented: .constant(true)) { WelcomeBackSample(remember: false) }
}

#Preview("Anything to remember · sheet") {
    Color.clear.nudgeSky().nudgeSheet(isPresented: .constant(true)) { WelcomeBackSample(remember: true) }
}
