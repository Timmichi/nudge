import SwiftUI

/// What the tray's "Due day and pings" holds (spec 012, "The due day tray"; board "Due day and pings", Tim 2026-12-23):
/// DUE, a day with no time, with No day yet beside the label; under it PINGS, the same rows as on the reminder card.
/// With No day yet there are no pings. One date of a repeat always has a day, never one that `isTaken`. The screen puts
/// it in a `PickerTray`, and scrolls it when there are many pings.
public struct ReminderDueFields: View {
    @Binding var day: String?
    let days: [String]
    let today: String
    let pings: [ReminderPingLine]
    let isTaken: ((String) -> Bool)?
    let more: () -> Void
    let changePing: (Int) -> Void
    let addPing: () -> Void

    /// - Parameters:
    ///   - day: the due day ("2026-11-26"); nil for No day yet.
    ///   - days: the days to offer as tiles, in order.
    ///   - isTaken: on one date of a repeat, the days another of its dates is on; nil for one that doesn't repeat.
    ///   - more: More…: any later day, on the month.
    public init(
        day: Binding<String?>, days: [String], today: String, pings: [ReminderPingLine],
        isTaken: ((String) -> Bool)? = nil, more: @escaping () -> Void, changePing: @escaping (Int) -> Void,
        addPing: @escaping () -> Void
    ) {
        _day = day
        self.days = days
        self.today = today
        self.pings = pings
        self.isTaken = isTaken
        self.more = more
        self.changePing = changePing
        self.addPing = addPing
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack {
                label("Due")
                Spacer()
                if isTaken == nil { noDay }
            }
            DayTiles(
                selection: $day, days: days, style: .week(today: today), isTaken: isTaken ?? { _ in false }, more: more)
            if day != nil {
                label("Pings").padding(.top, NudgeSpace.m)
                FieldGroup { ReminderPingRows(pings: pings, change: changePing, add: addPing) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ words: String) -> some View {
        Text(words).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
    }

    /// Quiet words in line with the tiles; picked, they turn white on the picked tile's colour and don't move.
    private var noDay: some View {
        let picked = day == nil
        return Button {
            day = nil
        } label: {
            Text("No day yet").font(NudgeFont.link).foregroundStyle(picked ? NudgeColor.onFill : NudgeColor.inkSoft)
                .padding(.horizontal, NudgeSpace.m).frame(minHeight: 30)
                .background(picked ? NudgeColor.night : .clear, in: Capsule())
                // Drawn as words; the tap area is the full 44.
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, -NudgeSpace.m).padding(.vertical, -NudgeSpace.s)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// Every state, for previews, the gallery and the snapshot tests: due today with its ping, a later day in the last tile
/// with two pings, a day with no ping, No day yet, and one date of a repeat (every Tuesday and Friday, and every day).
public struct ReminderDueFieldsStates: View {
    /// The snapshots take them in parts, so each picture stays under the 200 KB image limit: `pings`, the two with
    /// pings; `none`, the two without; `repeating`, the two that repeat.
    public enum Part: Sendable { case all, pings, none, repeating }

    let part: Part

    public init(_ part: Part = .all) { self.part = part }

    private static let week = (0..<5).map { LocalDay.adding($0, to: "2026-11-24") }

    public var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            if part == .all || part == .pings {
                tray("Pick up Sam's jersey", "2026-11-24", [.init(sentence: "Pings you today at 6 PM")])
                tray(
                    "Mon, Dec 28 · was today", "2026-12-28",
                    [
                        .init(sentence: "Pings you a week before", when: "Mon, Dec 21 at 9 AM"),
                        .init(sentence: "Pings you that day at 6 PM"),
                    ], days: Self.week.dropLast() + ["2026-12-28"])
            }
            if part == .all || part == .repeating {
                tray("Take out the bins", "2026-11-24", [.init(sentence: "Pings you today at 6 PM")]) {
                    ["2026-11-27", "2026-12-01"].contains($0)
                }
                tray("Take vitamins", "2026-11-24", [.init(sentence: "Pings you today at 9 AM")]) { $0 != "2026-11-24" }
            }
            if part == .all || part == .none {
                tray("Thu, Nov 26 · was today", "2026-11-26", [])
                tray("No day yet · was today", nil, [])
            }
        }
        .environment(\.editBarFits, true)
    }

    private func tray(
        _ detail: String, _ day: String?, _ pings: [ReminderPingLine], days: [String] = Self.week,
        isTaken: ((String) -> Bool)? = nil
    ) -> some View {
        PickerTray(
            title: "Due day and pings", detail: detail, systemImage: "calendar", height: 0, cancel: {}, keep: {},
            picker: {
                ReminderDueFields(
                    day: .constant(day), days: days, today: "2026-11-24", pings: pings,
                    isTaken: isTaken, more: {}, changePing: { _ in }, addPing: {})
            })
    }
}

#Preview("Due day and pings") {
    ScrollView { ReminderDueFieldsStates() }.nudgeSoftPage()
}

#Preview("Due day and pings, dark") {
    ScrollView { ReminderDueFieldsStates() }.nudgeSoftPage().preferredColorScheme(.dark)
}
