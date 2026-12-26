import SwiftUI

/// One question in the morning check-in (spec 008; board "Next morning" and "Let it go"): the friend's face, the
/// question, why it's asked, and the answers under it. A tap only picks; Save sends. Answers sit side by side, and one
/// above the other when their words don't fit.
public struct CheckInCard: View {
    public struct Answer: Sendable {
        let title: String
        let picked: Bool
        let pick: @MainActor @Sendable () -> Void

        public init(_ title: String, picked: Bool, pick: @escaping @MainActor @Sendable () -> Void) {
            self.title = title
            self.picked = picked
            self.pick = pick
        }
    }

    let question: String
    let detail: String
    let name: String
    let photo: Image?
    let answers: [[Answer]]
    let warning: String?
    let tryAgain: (() -> Void)?

    /// - Parameters:
    ///   - question: "Did you call Mom yesterday?"
    ///   - detail: why it's asked: "You promised to.", "Leo was due."
    ///   - name: the friend's first and last name, for the initials when there's no photo.
    ///   - answers: in rows, as they show. Under a picked Yes the screen adds a row with what you did.
    ///   - warning: what the picked answer costs, before you save: "This puts out your 22-day flame, and Mom shows
    ///     Drifting."
    ///   - tryAgain: the answer didn't save: "Couldn't save · Try again" shows under the answers, and a tap sends it.
    public init(
        _ question: String, detail: String, name: String, photo: Image?, answers: [[Answer]], warning: String? = nil,
        tryAgain: (() -> Void)? = nil
    ) {
        self.question = question
        self.detail = detail
        self.name = name
        self.photo = photo
        self.answers = answers
        self.warning = warning
        self.tryAgain = tryAgain
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.m) {
                FriendFace(name: name, photo: photo, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(question).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                    Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            // The tap areas are 6 pt taller than the pills, so 6 here leaves 12 between them.
            VStack(spacing: 6) {
                ForEach(Array(answers.enumerated()), id: \.offset) { _, row in
                    HalvesOrStacked(spacing: NudgeSpace.s) {
                        ForEach(row, id: \.title) { answer in
                            ChoicePill(answer.title, selected: answer.picked, size: .answer, action: answer.pick)
                        }
                    }
                }
            }
            .padding(.vertical, -3)
            if let warning { FlameNote(warning) }
            if let tryAgain { TryAgainRow(action: tryAgain) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .nudgeCard(radius: NudgeRadius.row)
        .accessibilityElement(children: .contain)
        // It shows up below the answer, where VoiceOver isn't yet.
        .onChange(of: warning) { if let warning { AccessibilityNotification.Announcement(warning).post() } }
        .onChange(of: tryAgain == nil) { _, saved in
            if !saved { AccessibilityNotification.Announcement("Couldn’t save \(question)").post() }
        }
    }
}

/// An answer that didn't save, with the way to send it again. The pick stays as it was.
private struct TryAgainRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.s) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(NudgeColor.danger).accessibilityHidden(true)
                (Text("Couldn’t save · ").foregroundStyle(NudgeColor.inkSoft)
                    + Text("Try again").foregroundStyle(NudgeColor.ink).bold())
            }
            .font(NudgeFont.body(15, .medium, relativeTo: .body))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
    }
}

/// The glass pill under the day strip while questions from yesterday wait: "2 to answer". A tap opens them.
public struct ToAnswerPill: View {
    let count: Int
    let open: () -> Void

    public init(_ count: Int, open: @escaping () -> Void) {
        self.count = count
        self.open = open
    }

    public var body: some View {
        Button(action: open) {
            HStack(spacing: NudgeSpace.s) {
                Image(systemName: "questionmark.circle").font(NudgeFont.chip).foregroundStyle(NudgeColor.maroon)
                    .accessibilityHidden(true)
                Text("\(count) to answer").font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
                    .foregroundStyle(NudgeColor.ink)
            }
            .padding(.leading, NudgeSpace.m).padding(.trailing, 14)
            .frame(minHeight: 35)
            .nudgeGlass(.chip, in: Capsule())
            // Drawn 35 pt tall; the tap area is the full 44.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the questions from yesterday")
    }
}

/// The check-in's questions as on the board: nothing picked, Yes with what you did, Let it go with what it costs, and a
/// long name; and one that didn't save. Taps change nothing here.
public struct CheckInCardStates: View {
    public enum Part: Sendable { case yes, letGo, long, failed }
    let part: Part

    public init(_ part: Part) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            switch part {
            case .yes:
                ToAnswerPill(2) {}
                Self.mom(picked: nil)
                Self.leo(picked: "Yes")
            case .letGo:
                ToAnswerPill(1) {}
                Self.mom(picked: "Let it go")
                Self.leo(picked: "Not yet")
            case .failed:
                Self.mom(picked: "Yes, I did", failed: true)
                Self.leo(picked: "Not yet")
            case .long:
                CheckInCard(
                    "Did you help Christopher-James move the piano yesterday?", detail: "You promised to.",
                    name: "Christopher-James Montgomery", photo: nil,
                    answers: Self.rows(
                        [["Yes, I did", "Not yet"], ["Christopher-James cancelled", "Let it go"]], picked: ["Let it go"]
                    ),
                    warning: "This puts out your 365-day flame, and Christopher-James shows Drifting.")
            }
        }
    }

    private static func mom(picked: String?, failed: Bool = false) -> CheckInCard {
        CheckInCard(
            "Did you call Mom yesterday?", detail: "You promised to.", name: "Mom", photo: SampleFace.named("mom"),
            answers: rows([["Yes, I did", "Not yet"], ["Mom cancelled", "Let it go"]], picked: [picked]),
            warning: picked == "Let it go" ? "This puts out your 22-day flame, and Mom shows Drifting." : nil,
            tryAgain: failed ? {} : nil)
    }

    private static func leo(picked: String) -> CheckInCard {
        CheckInCard(
            "Did you catch up with Leo yesterday?", detail: "Leo was due.", name: "Leo", photo: SampleFace.named("leo"),
            answers: rows(
                [["Yes", "Not yet"]] + (picked == "Yes" ? [["Texted", "Called", "Met up", "More"]] : []),
                picked: [picked, "Texted"]))
    }

    private static func rows(_ titles: [[String]], picked: [String?]) -> [[CheckInCard.Answer]] {
        titles.map { $0.map { title in .init(title, picked: picked.contains(title)) {} } }
    }
}

#Preview("Check-in") { CheckInCardStates(.yes).padding().nudgeSoftPage() }
#Preview("Check-in, dark") { CheckInCardStates(.yes).padding().nudgeSoftPage().preferredColorScheme(.dark) }
#Preview("Let it go") { CheckInCardStates(.letGo).padding().nudgeSoftPage() }
#Preview("Let it go, dark") { CheckInCardStates(.letGo).padding().nudgeSoftPage().preferredColorScheme(.dark) }
#Preview("Couldn’t save") { CheckInCardStates(.failed).padding().nudgeSoftPage() }
#Preview("A long name") { CheckInCardStates(.long).padding().nudgeSoftPage() }
#Preview("Check-in, large text") {
    ScrollView { CheckInCardStates(.letGo).padding() }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}
