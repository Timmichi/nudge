import SwiftUI

/// One day in the streak sheet's month (main spec F7): how it settled, or not yet.
public struct StreakDay: Identifiable, Sendable {
    public enum Result: Sendable {
        /// It added one to the streak: a flame.
        case showedUp
        /// Everything answered, nothing done for anyone: a small dot.
        case quiet
        /// Not cleared: the date alone, and a tap says why.
        case missed
        /// Not settled: today, a day still waiting in the check-in, a day still to come, or before you joined.
        case notSettled
    }

    /// "2026-11-17".
    public let id: String
    /// The date in the month: 17.
    public let number: Int
    public let result: Result
    public let isToday: Bool
    /// On a missed day: its date in words ("Tue, Nov 17"), for the line a tap shows.
    public let date: String
    /// On a missed day: what was left, in words ("'Bring Noah some soup' wasn't answered").
    public let why: String?

    public init(id: String, number: Int, result: Result, isToday: Bool = false, date: String = "", why: String? = nil) {
        self.id = id
        self.number = number
        self.result = result
        self.isToday = isToday
        self.date = date
        self.why = why
    }
}

/// The streak sheet's month (frames `Sheet/streak` and `Sheet/streak · missed day`): the month's name and how many days
/// were missed, then the days under their weekdays: a flame on each day that added one, a small dot on a quiet day, the
/// date alone on a missed one, and today ringed. Tapping a missed day says why, in a dark card over the next week; this
/// is the only place a nudge nobody answered ever shows (Q35 f). The screen gives the words and the days.
public struct StreakMonth: View {
    let name: String
    let missed: String?
    let weekdays: [String]
    let leading: Int
    let days: [StreakDay]
    @State private var picked: String?

    /// - Parameters:
    ///   - name: "November".
    ///   - missed: "1 missed day"; nil for none.
    ///   - weekdays: the seven column heads, in the phone's order ("S", "M", …).
    ///   - leading: empty places before the 1st, so it sits under its weekday.
    ///   - days: every day of the month, in order.
    ///   - showing: a missed day whose why shows from the start (for previews).
    public init(
        name: String, missed: String?, weekdays: [String], leading: Int, days: [StreakDay], showing: String? = nil
    ) {
        self.name = name
        self.missed = missed
        self.weekdays = weekdays
        self.leading = max(0, min(leading, 6))
        self.days = days
        _picked = State(initialValue: showing)
    }

    /// The month in rows of seven, empty places as nil.
    private var weeks: [[StreakDay?]] {
        let places: [StreakDay?] = Array(repeating: nil, count: leading) + days.map { $0 }
        return stride(from: 0, to: places.count, by: 7).map { start in
            let week = Array(places[start..<min(start + 7, places.count)])
            return week + Array(repeating: nil, count: 7 - week.count)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack {
                Text(name).eyebrow(.section).foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
                Spacer(minLength: NudgeSpace.s)
                if let missed { Text(missed).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft) }
            }
            HStack(spacing: NudgeSpace.xs) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                let last = index == weeks.count - 1
                HStack(spacing: NudgeSpace.xs) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        Group {
                            if let day { cell(day) } else { Color.clear }
                        }
                        .frame(maxWidth: .infinity).frame(height: 30)
                    }
                }
                // The why of a missed day this week hangs over the next week, as the frame draws it; in the last week,
                // over the week before, so it stays inside the month.
                .overlay(alignment: last ? .bottom : .top) {
                    if let day = week.compactMap(\.self).first(where: { $0.id == picked }), let why = day.why {
                        MissedDayCard(date: day.date, why: why).offset(y: last ? -36 : 36)
                            .onTapGesture { picked = nil }
                            .transition(.opacity)
                    }
                }
                .zIndex(week.contains { $0?.id == picked } ? 1 : 0)
            }
        }
        .padding(14)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
        .animation(NudgeMotion.settle, value: picked)
    }

    @ViewBuilder private func cell(_ day: StreakDay) -> some View {
        switch day.result {
        case .showedUp:
            Image(systemName: "flame").font(NudgeFont.body(12, .bold, relativeTo: .caption))
                .foregroundStyle(NudgeColor.coral)
                .frame(width: 26, height: 26)
                .background(NudgeColor.coral.opacity(0.16), in: Circle())
                .overlay { if day.isToday { Circle().strokeBorder(NudgeColor.coral, lineWidth: 1.5) } }
                .accessibilityElement().accessibilityLabel("\(day.number), showed up")
        case .quiet:
            Circle().fill(NudgeColor.quiet).frame(width: 6, height: 6)
                .frame(width: 26, height: 26)
                .accessibilityElement().accessibilityLabel("\(day.number), quiet day")
        case .missed:
            Button {
                picked = picked == day.id ? nil : day.id
            } label: {
                Text("\(day.number)").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(day.number), missed")
            .accessibilityHint(day.why ?? "")
        case .notSettled:
            Text("\(day.number)")
                .font(day.isToday ? NudgeFont.label : NudgeFont.caption)
                .foregroundStyle(day.isToday ? NudgeColor.coral : NudgeColor.quiet)
                .frame(width: 26, height: 26)
                .overlay { if day.isToday { Circle().strokeBorder(NudgeColor.coral, lineWidth: 1.5) } }
                .accessibilityLabel(day.isToday ? "\(day.number), today" : "\(day.number)")
        }
    }
}

/// Why a day was missed (frame `Sheet/streak · missed day`): its date over what was left, on ink.
private struct MissedDayCard: View {
    let date: String
    let why: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(date) · missed").eyebrow(.section).foregroundStyle(NudgeColor.gold)
            Text(why).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.onFill)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
        .background(NudgeColor.toast, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .shadow(color: NudgeColor.softShadow, radius: 8, y: 6)
        .accessibilityElement(children: .combine)
    }
}

/// A row of small numbers under a sheet's main one (the streak sheet's Best, Showed up and Next milestone): each a
/// quiet label over its value.
public struct StatTiles: View {
    public struct Tile: Sendable {
        let label: String
        let value: String
        public init(_ label: String, _ value: String) {
            self.label = label
            self.value = value
        }
    }

    let tiles: [Tile]

    public init(_ tiles: [Tile]) { self.tiles = tiles }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tile.label).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                    Text(tile.value).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                        .minimumScaleFactor(0.8)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(NudgeSpace.m)
                .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
                .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.line))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A short rule in a quiet card, with an icon (the streak sheet's "Never miss twice").
public struct RuleCard: View {
    let title: String
    let words: String
    let systemImage: String

    public init(_ title: String, words: String, systemImage: String) {
        self.title = title
        self.words = words
        self.systemImage = systemImage
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NudgeSpace.m) {
            Image(systemName: systemImage).font(NudgeFont.label).foregroundStyle(NudgeColor.quiet)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                Text(words).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(NudgeColor.paper.opacity(0.6), in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .accessibilityElement(children: .combine)
    }
}

/// The streak sheet's parts in their states, for previews and the gallery: a month with every kind of day (tap the
/// 17th), and the tiles.
struct StreakSheetStates: View {
    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            SheetCount("41", caption: "days you showed up", label: "41 days you showed up") {
                StreakFlame(days: 41, size: 44)
            }
            StreakMonth(
                name: "November", missed: "1 missed day", weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 0,
                days: (1...30).map { day in
                    StreakDay(
                        id: "2026-11-\(day)", number: day,
                        result: day == 17 ? .missed : day == 9 ? .quiet : day < 26 ? .showedUp : .notSettled,
                        isToday: day == 26, date: "Tue, Nov 17",
                        why: day == 17 ? "‘Bring Noah some soup’ wasn’t answered." : nil)
                })
            RuleCard(
                "Never miss twice",
                words: "A missed day adds nothing. Two missed days in a row start it over. Quiet days, with everything "
                    + "answered and nothing done, change nothing.", systemImage: "flame")
            StatTiles([
                .init("Best", "41 days"), .init("Showed up", "212 days"), .init("Next milestone", "50 · in 9 days"),
            ])
        }
    }
}

#Preview("Streak sheet parts") {
    ScrollView { StreakSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky)
}

#Preview("Streak sheet parts, dark") {
    ScrollView { StreakSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky).preferredColorScheme(.dark)
}

#Preview("A month just started") {
    StreakMonth(
        name: "December", missed: nil, weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 2,
        days: (1...31).map { StreakDay(id: "d\($0)", number: $0, result: .notSettled, isToday: $0 == 1) }
    )
    .padding(NudgeSpace.l).background(NudgeColor.sky)
}

#Preview("A missed day in the last week, tapped") {
    StreakMonth(
        name: "December", missed: "1 missed day", weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 2,
        days: (1...31).map {
            StreakDay(
                id: "d\($0)", number: $0, result: $0 == 29 ? .missed : .showedUp, date: "Tue, Dec 29",
                why: "Broke Basketball with Sam.")
        }, showing: "d29"
    )
    .padding(NudgeSpace.l).background(NudgeColor.sky)
}

#Preview("A missed day, tapped") {
    StreakMonth(
        name: "November", missed: "1 missed day", weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 0,
        days: (1...30).map {
            StreakDay(
                id: "d\($0)", number: $0, result: $0 == 17 ? .missed : $0 < 26 ? .showedUp : .notSettled,
                isToday: $0 == 26, date: "Tue, Nov 17", why: "‘Bring Noah some soup’ wasn’t answered.")
        }, showing: "d17"
    )
    .padding(NudgeSpace.l).background(NudgeColor.sky)
}
