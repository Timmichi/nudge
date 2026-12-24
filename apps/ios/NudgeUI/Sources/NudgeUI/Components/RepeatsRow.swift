import SwiftUI

/// What the Repeats row says (`specs/016-repeats/spec.md`, rule 1).
public struct RepeatsLine: Equatable, Sendable {
    /// "Never", "Every day", "Every 2 weeks on Mon, Wed, Fri".
    public let value: String
    /// "Done 5 of the last 7 days", under Repeats; nil for none yet.
    public let history: String?
    /// The "How it repeats" tray is open for it.
    public let lit: Bool

    public init(value: String, history: String? = nil, lit: Bool = false) {
        self.value = value
        self.history = history
        self.lit = lit
    }
}

/// How often a reminder or a promise comes back: "Repeats", and on the right "Never" or "Every day" (board "Exploring ·
/// repeats and new day, no date strips", approved by Tim on 2026-12-23). One row for both cards, in their `FieldGroup`.
/// "Repeats" and the history line are never cut: a long value ends in "…". Drawn only, as `FieldRow`: the card wraps it
/// in a button that opens the tray.
public struct RepeatsRow: View {
    let line: RepeatsLine
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ line: RepeatsLine) { self.line = line }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "repeat").font(NudgeFont.textStrong)
                .foregroundStyle(line.lit ? NudgeColor.maroon : NudgeColor.ink)
                .frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Repeats").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                if valueUnder { value }
                if let history = line.history {
                    Text(history).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
            Spacer(minLength: 0)
            if !valueUnder { value }
            Image(systemName: "chevron.right").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.s)
        .frame(minHeight: 50)
        .background { if line.lit { Rectangle().fill(NudgeColor.openRow) } }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Repeats")
        .accessibilityValue([line.value, line.history].compactMap(\.self).joined(separator: ", "))
        .accessibilityHint("Change how it repeats")
    }

    /// One line whatever it says, so the card keeps its height while the tray changes it.
    private var value: some View {
        Text(line.value).font(line.lit ? NudgeFont.label : NudgeFont.link)
            .foregroundStyle(line.lit ? NudgeColor.maroon : NudgeColor.inkSoft).lineLimit(1)
    }

    /// At large text the value goes under "Repeats": beside it, or beside the history line, there's no room for it.
    private var valueUnder: Bool { typeSize > (line.history == nil ? .xxxLarge : .xLarge) }
}

/// Every state of the row on both cards, for previews, the gallery and the snapshot tests (the board's frames 1, 2, 7
/// and 9): never, being changed, with its history, and values too long for the row.
public struct RepeatsRowStates: View {
    /// Which card, so each snapshot picture stays small.
    public enum Part: CaseIterable, Sendable { case reminder, promise }

    let parts: [Part]

    public init(_ parts: [Part] = Part.allCases) { self.parts = parts }

    private static let long = "Every 2 weeks on Mon, Wed, Fri"

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            if parts.contains(.reminder) {
                reminder(RepeatsLine(value: "Never"))
                reminder(RepeatsLine(value: "Every day", lit: true))
                reminder(RepeatsLine(value: "Every day", history: "Done 5 of the last 7 days"))
            }
            if parts.contains(.promise) {
                promise(RepeatsLine(value: "Every Tue"))
                promise(RepeatsLine(value: Self.long, lit: true))
                promise(RepeatsLine(value: Self.long, history: "Kept 9 of the last 12"))
            }
        }
    }

    private func reminder(_ repeats: RepeatsLine) -> some View {
        ReminderFields(
            details: "", day: "Tomorrow, Wed Nov 25",
            pings: [ReminderPingLine(sentence: "Pings you that day", when: "Wed, Nov 25 at 9 AM")], who: nil,
            repeats: repeats)
    }

    private func promise(_ repeats: RepeatsLine) -> some View {
        FieldGroup {
            FieldRow(systemImage: "calendar", value: "Today, Tue Nov 24", trailing: .link("Move"))
            FieldRow(systemImage: "clock", value: "6 PM")
            RepeatsRow(repeats)
            FieldRow(systemImage: "cup.and.saucer", label: "Counts as", value: "Meet up")
        }
    }
}

#Preview("Repeats row") {
    ScrollView { RepeatsRowStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Repeats row, dark") {
    ScrollView { RepeatsRowStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
