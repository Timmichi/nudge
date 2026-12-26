import SwiftUI

/// One ping on the reminder card, in words (design A, Tim 2026-12-22): a sentence counted from the reminder's day, and
/// the date and time under it when the sentence doesn't say them.
public struct ReminderPingLine: Equatable, Sendable {
    /// "Pings you that day at 9 AM", "Pings you the day before".
    public let sentence: String
    /// "Sat, Mar 27 at 6 PM"; nil when the sentence says it all.
    public let when: String?

    public init(sentence: String, when: String? = nil) {
        self.sentence = sentence
        self.when = when
    }
}

/// A row under the day on the reminder card: a ping, "No ping", or the maroon "+ Another ping" / "+ Add a ping". Sits in
/// the card's `FieldGroup`, so it has no box of its own.
struct ReminderPingRow: View {
    enum Kind {
        case ping(ReminderPingLine)
        /// No ping: it waits in the reminders on its day.
        case none
        /// "Another ping", "Add a ping".
        case add(String)
    }

    let kind: Kind
    /// Being changed in the picker tray: the row is washed pink with a maroon edge.
    let lit: Bool

    init(_ kind: Kind, lit: Bool = false) {
        self.kind = kind
        self.lit = lit
    }

    var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: icon).font(NudgeFont.textStrong).foregroundStyle(iconInk)
                .frame(width: 22).accessibilityHidden(true)
            words.frame(maxWidth: .infinity, alignment: .leading)
            if case .ping = kind {
                Image(systemName: "chevron.right").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.s)
        .frame(minHeight: 50)
        .background { if lit { Rectangle().fill(NudgeColor.openRow) } }
        .overlay { if lit { Rectangle().strokeBorder(NudgeColor.maroon, lineWidth: 1.5) } }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint)
    }

    @ViewBuilder private var words: some View {
        switch kind {
        case .ping(let ping):
            VStack(alignment: .leading, spacing: 2) {
                Text(ping.sentence).font(NudgeFont.text.weight(.medium)).foregroundStyle(NudgeColor.ink)
                if let when = ping.when {
                    Text(when).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .none:
            VStack(alignment: .leading, spacing: 2) {
                Text("No ping").font(NudgeFont.text.weight(.medium)).foregroundStyle(NudgeColor.ink)
                Text("It waits in your reminders that day").font(NudgeFont.rowStatus)
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .add(let title):
            Text(title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.maroon)
        }
    }

    private var icon: String {
        switch kind {
        case .ping: "bell"
        case .none: "bell.slash"
        case .add: "plus"
        }
    }

    private var iconInk: Color {
        switch kind {
        case .ping: NudgeColor.maroon
        case .none: NudgeColor.inkSoft
        case .add: NudgeColor.maroon
        }
    }

    private var hint: String {
        switch kind {
        case .ping: "Change this ping"
        case .none: ""
        case .add: "Pick when it pings you"
        }
    }
}

/// A reminder's pings as rows of a `FieldGroup`: each ping, or "No ping", then "+ Another ping" or "+ Add a ping". The
/// same on the reminder card and in the tray's "Due day and pings".
struct ReminderPingRows: View {
    let pings: [ReminderPingLine]
    /// The one being changed in the picker tray.
    var lit: Int?
    let change: (Int) -> Void
    let add: () -> Void

    var body: some View {
        if pings.isEmpty {
            ReminderPingRow(.none)
        } else {
            ForEach(Array(pings.enumerated()), id: \.offset) { index, ping in
                Button {
                    change(index)
                } label: {
                    ReminderPingRow(.ping(ping), lit: index == lit)
                }
                .buttonStyle(.plain)
            }
        }
        Button(action: add) { ReminderPingRow(.add(pings.isEmpty ? "Add a ping" : "Another ping")) }
            .buttonStyle(.plain)
    }
}

/// The ping tray's choices (design A, frame A4): "How early, from Sun, Mar 28", then That day, The day before, 2 days
/// before, A week before and Pick a day, the one picked filled maroon. A choice that would be in the past is faded and
/// can't be picked. The screen puts the time wheel and "Remove this ping" under it, in a `PickerTray`.
public struct ReminderPingChoices: View {
    /// How early a ping comes before the reminder's day.
    public enum HowEarly: CaseIterable, Sendable {
        case thatDay, dayBefore, twoDaysBefore, weekBefore, pickADay

        public var title: String {
            switch self {
            case .thatDay: "That day"
            case .dayBefore: "The day before"
            case .twoDaysBefore: "2 days before"
            case .weekBefore: "A week before"
            case .pickADay: "Pick a day"
            }
        }
    }

    let from: String
    let picked: HowEarly
    let gone: Set<HowEarly>
    let pick: (HowEarly) -> Void

    /// - Parameters:
    ///   - from: the reminder's day ("Sun, Mar 28").
    ///   - gone: choices whose day has passed.
    public init(from: String, picked: HowEarly, gone: Set<HowEarly> = [], pick: @escaping (HowEarly) -> Void) {
        self.from = from
        self.picked = picked
        self.gone = gone
        self.pick = pick
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text("How early, from \(from)").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            FlowLine(spacing: NudgeSpace.s) {
                ForEach(HowEarly.allCases, id: \.self) { choice in
                    ChoicePill(choice.title, selected: choice == picked, size: .compact, fill: NudgeColor.maroonFill) {
                        pick(choice)
                    }
                    .disabled(gone.contains(choice))
                    .opacity(gone.contains(choice) ? 0.4 : 1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
