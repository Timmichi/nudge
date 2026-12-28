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
        /// Nobody was late, so the flame grew: a flame (spec 008, as are the next two).
        case grew
        /// Someone was 1 or 2 days late: a pause mark.
        case paused
        /// Someone was 3 days late or more: a ringed ×.
        case out
        /// Not settled: today, a day still waiting in the check-in, a day still to come, or before you joined.
        case notSettled
    }

    /// One thing that made a day a missed one: its title, and what happened to it ("You said it didn't happen").
    public struct Left: Sendable, Hashable {
        public let title: String
        public let what: String

        public init(_ title: String, _ what: String) {
            self.title = title
            self.what = what
        }
    }

    /// "2026-11-17".
    public let id: String
    /// The date in the month: 17.
    public let number: Int
    public let result: Result
    public let isToday: Bool
    /// On a missed day: its date in words ("Tue, Nov 17"), for the card a tap shows.
    public let date: String
    /// On a missed day: everything that made it one, a line each.
    public let left: [Left]

    public init(
        id: String, number: Int, result: Result, isToday: Bool = false, date: String = "", left: [Left] = []
    ) {
        self.id = id
        self.number = number
        self.result = result
        self.isToday = isToday
        self.date = date
        self.left = left
    }
}

/// The streak sheet's month (frames `Sheet/streak` and `Sheet/streak · missed day`): the month's name and how many days
/// were missed, then the days under their weekdays: a flame on each day that added one, a small dot on a quiet day, the
/// date alone on a missed one, and today ringed. Tapping a missed day fills it in and opens a dark card under the days
/// with everything that made it a missed day, one line each; this is the only place a nudge nobody answered ever shows
/// (Q35 f). The card is part of the month, so the month grows to hold it at any text size. The screen gives the words
/// and the days.
public struct StreakMonth: View {
    let name: String
    let missed: String?
    let legend: Bool
    let weekdays: [String]
    let leading: Int
    let days: [StreakDay]
    @State private var picked: String?
    @State private var cardHeight: CGFloat = 0

    /// - Parameters:
    ///   - name: "November".
    ///   - missed: "1 missed day"; nil for none.
    ///   - legend: what the flame and the pause mark mean, and the × in a month that has one, beside the month's name.
    ///   - weekdays: the seven column heads, in the phone's order ("S", "M", …).
    ///   - leading: empty places before the 1st, so it sits under its weekday.
    ///   - days: every day of the month, in order.
    ///   - showing: a missed day whose card shows from the start (for previews).
    public init(
        name: String, missed: String? = nil, legend: Bool = false, weekdays: [String], leading: Int,
        days: [StreakDay], showing: String? = nil
    ) {
        self.name = name
        self.missed = missed
        self.legend = legend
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
        let open = days.first { $0.id == picked && !$0.left.isEmpty }
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            grid
            if let open {
                MissedDayCard(date: open.date, left: open.left)
                    .onTapGesture { picked = nil }
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        cardHeight = $0
                    }
                    .transition(.opacity)
            }
        }
        .padding(14)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
        .animation(NudgeMotion.settle, value: picked)
        .preference(key: OpenCardRoom.self, value: open == nil ? 0 : cardHeight + NudgeSpace.s)
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack {
                if legend {
                    Text(name).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Text(name).eyebrow(.section).foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: NudgeSpace.s)
                if legend {
                    HStack(spacing: NudgeSpace.m) {
                        key("flame", NudgeColor.coral, "grew")
                        key("pause", NudgeColor.inkSoft, "paused")
                        if days.contains(where: { $0.result == .out }) { key("xmark", NudgeColor.inkSoft, "out") }
                    }
                    // Each day says its own.
                    .accessibilityHidden(true)
                }
                if let missed { Text(missed).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft) }
            }
            HStack(spacing: NudgeSpace.xs) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: NudgeSpace.xs) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        Group {
                            if let day { cell(day) } else { Color.clear }
                        }
                        .frame(maxWidth: .infinity).frame(height: 30)
                    }
                }
            }
        }
        // Past this, seven days no longer fit across the phone (as the day picker's month); the card below still grows.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// A mark and what it means ("grew").
    private func key(_ systemImage: String, _ color: Color, _ word: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage).font(NudgeFont.pillDetail.weight(.bold)).foregroundStyle(color)
            Text(word).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
        }
    }

    /// A day as VoiceOver reads it, today said last whatever the day's mark: "26, flame grew, today".
    private static func said(_ day: StreakDay, _ how: String? = nil) -> String {
        [String(day.number), how, day.isToday ? "today" : nil].compactMap(\.self).joined(separator: ", ")
    }

    /// A day's mark on its circle, ringed today.
    private func mark(
        _ day: StreakDay, _ systemImage: String, _ color: Color, on fill: Color, spoken: String
    ) -> some View {
        Image(systemName: systemImage).font(NudgeFont.body(12, .bold, relativeTo: .caption))
            .foregroundStyle(color)
            .frame(width: 26, height: 26)
            .background(fill, in: Circle())
            .overlay { if day.isToday { Circle().strokeBorder(color, lineWidth: 1.5) } }
            .accessibilityElement().accessibilityLabel(Self.said(day, spoken))
    }

    @ViewBuilder private func cell(_ day: StreakDay) -> some View {
        switch day.result {
        case .showedUp:
            mark(day, "flame", NudgeColor.coral, on: NudgeColor.coral.opacity(0.16), spoken: "showed up")
        case .grew:
            mark(day, "flame", NudgeColor.coral, on: NudgeColor.coral.opacity(0.16), spoken: "flame grew")
        case .paused:
            mark(day, "pause", NudgeColor.inkSoft, on: NudgeColor.field, spoken: "flame paused")
        case .out:
            mark(day, "xmark", NudgeColor.inkSoft, on: .clear, spoken: "flame out")
                .overlay { if !day.isToday { Circle().strokeBorder(NudgeColor.quiet.opacity(0.5)).padding(2) } }
        case .quiet:
            Circle().fill(NudgeColor.quiet).frame(width: 6, height: 6)
                .frame(width: 26, height: 26)
                .accessibilityElement().accessibilityLabel(Self.said(day, "quiet day"))
        case .missed:
            let open = picked == day.id
            Button {
                picked = open ? nil : day.id
            } label: {
                // The day whose card is open is filled with the card's ink, so the two read as one.
                Text("\(day.number)").font(NudgeFont.caption)
                    .foregroundStyle(open ? NudgeColor.onFill : NudgeColor.inkSoft)
                    .frame(width: 26, height: 26)
                    .background { if open { Circle().fill(NudgeColor.toast) } }
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.said(day, "missed"))
            .accessibilityHint(day.left.map { "\($0.title). \($0.what)." }.joined(separator: " "))
            .accessibilityAddTraits(open ? .isSelected : [])
        case .notSettled:
            Text("\(day.number)")
                .font(day.isToday ? NudgeFont.label : NudgeFont.caption)
                .foregroundStyle(day.isToday ? NudgeColor.coral : NudgeColor.quiet)
                .frame(width: 26, height: 26)
                .overlay { if day.isToday { Circle().strokeBorder(NudgeColor.coral, lineWidth: 1.5) } }
                .accessibilityLabel(Self.said(day))
        }
    }
}

/// How much taller a missed day's open card makes the month.
struct OpenCardRoom: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

/// Why a day was missed (frame `Sheet/streak · missed day`), under the month's days: its date, then each thing that made
/// it a missed day, its title over what happened to it, on ink.
private struct MissedDayCard: View {
    let date: String
    let left: [StreakDay.Left]

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text("\(date) · missed").eyebrow(.section).foregroundStyle(NudgeColor.gold)
            // By place: two things can have the same words (two promises both called "Call Mom").
            ForEach(Array(left.enumerated()), id: \.offset) { _, thing in
                VStack(alignment: .leading, spacing: 2) {
                    Text(thing.title).font(NudgeFont.textStrong)
                    Text(thing.what).font(NudgeFont.rowStatus)
                }
                .foregroundStyle(NudgeColor.onFill)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
        .background(NudgeColor.toast, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .accessibilityElement(children: .combine)
    }
}

/// A row of small numbers under a sheet's main one (the streak sheet's streak, total and next milestone): each a quiet
/// label over its value. When they don't fit side by side (large text), they stack, each on as many lines as it needs.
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NudgeSpace.s) { tileViews(lines: 1) }
            VStack(spacing: NudgeSpace.s) { tileViews(lines: nil) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tileViews(lines: Int?) -> some View {
        ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
            VStack(alignment: .leading, spacing: 2) {
                // "Next milestone" is a little wider than a third of the narrowest phone.
                Text(tile.label).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft)
                    .minimumScaleFactor(0.7)
                Text(tile.value).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
            }
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(NudgeSpace.m)
            .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
            .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.line))
            .accessibilityElement(children: .combine)
        }
    }
}

/// A short rule in a quiet card, with an icon (the streak sheet's "Never miss twice").
public struct RuleCard: View {
    let title: String
    let words: String
    /// Nil shows the maroon handshake, a promise's mark.
    let systemImage: String?
    let tint: Color

    /// - Parameter tint: the icon's colour: quiet, or maroon when the card is about a friend ("Leo is 1 day late").
    public init(_ title: String, words: String, systemImage: String, tint: Color = NudgeColor.quiet) {
        self.title = title
        self.words = words
        self.systemImage = systemImage
        self.tint = tint
    }

    /// A rule about promises, with their maroon handshake ("Keep a promise: 10 more").
    public init(promise title: String, words: String) {
        self.title = title
        self.words = words
        systemImage = nil
        tint = NudgeColor.maroon
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NudgeSpace.m) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage).font(NudgeFont.label)
                } else {
                    Image("stamp-handshake", bundle: .module).resizable().scaledToFit().frame(width: 18, height: 18)
                }
            }
            .foregroundStyle(tint).accessibilityHidden(true)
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

/// The streak and stars page's states, for previews, the gallery and the snapshot tests: the page with each tile picked
/// and with no streak, and a month whose missed day had three reasons.
public struct StreakSheetStates: View {
    public enum Part: Sendable {
        /// The page as the pill on Today opens it: a month with every kind of day, never miss twice, and the tiles.
        case streak
        /// The page with the stars tile picked: the week and what each kind is worth.
        case stars
        /// The page the day after a streak starts over: the flame is grey, over a 0.
        case noStreak
        /// The month alone, with the 8th open: a promise you didn't keep and two things you didn't answer.
        case threeReasons
        /// The month with the 17th open, and the tiles: the parts whose layout changes at large text sizes.
        case monthAndTiles
    }

    let part: Part

    public init(_ part: Part = .streak) { self.part = part }

    static let rule =
        "A day adds 1 when you do something for a friend and answer everything else for your friends. Miss one day and "
        + "you keep your streak. Miss 2 in a row and it starts over."

    public var body: some View {
        switch part {
        case .streak: page(streak: 41, stars: 12_400, opensOn: .streak)
        case .stars: page(streak: 41, stars: 12_400, opensOn: .stars)
        case .noStreak: page(streak: 0, stars: 0, opensOn: .streak)
        case .threeReasons:
            StreakMonth(
                name: "December", missed: "You missed 1 day", weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 2,
                days: (1...31).map { day in
                    StreakDay(
                        id: "2026-12-\(day)", number: day,
                        result: day == 8 ? .missed : day == 6 ? .quiet : day < 15 ? .showedUp : .notSettled,
                        isToday: day == 15, date: "Tue, Dec 8",
                        left: day == 8
                            ? [
                                .init("Basketball", "You didn’t keep this promise."),
                                .init("Text Sam about Friday", "You didn’t answer it."),
                                .init("Call Mom", "You didn’t answer it."),
                            ] : [])
                }, showing: "2026-12-8")
        case .monthAndTiles:
            VStack(spacing: NudgeSpace.m) {
                november(showing: "2026-11-17")
                tiles
            }
        }
    }

    private func page(streak: Int, stars: Int, opensOn: StreakStarsSide) -> some View {
        StreakStarsPage(streak: streak, stars: stars, opensOn: opensOn) {
            november(showing: nil)
            RuleCard("Never miss twice", words: Self.rule, systemImage: "flame")
            tiles
        } starsSide: {
            StarsWeek(week: 320, limit: 800)
            StarValues("Stars for each", rows: StarsSheetStates.rows)
        }
    }

    private func november(showing: String?) -> some View {
        StreakMonth(
            name: "November", missed: "You missed 1 day", weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 0,
            days: (1...30).map { day in
                StreakDay(
                    id: "2026-11-\(day)", number: day,
                    result: day == 17 ? .missed : day == 9 ? .quiet : day < 26 ? .showedUp : .notSettled,
                    isToday: day == 26, date: "Tue, Nov 17",
                    left: day == 17 ? [.init("Bring Noah some soup", "You didn’t answer it.")] : [])
            }, showing: showing)
    }

    private var tiles: some View {
        StatTiles([.init("Longest flame", "41 days"), .init("In all", "212 days"), .init("Next milestone", "50 days")])
    }
}

#Preview("A missed day with three reasons") {
    ScrollView { StreakSheetStates(.threeReasons).padding(NudgeSpace.l) }.background(NudgeColor.sky)
}

#Preview("Largest text") {
    ScrollView { StreakSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky)
        .dynamicTypeSize(.accessibility5)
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
        name: "December", missed: "You missed 1 day", weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 2,
        days: (1...31).map {
            StreakDay(
                id: "d\($0)", number: $0, result: $0 == 29 ? .missed : .showedUp, date: "Tue, Dec 29",
                left: [.init("Basketball with Sam", "You didn’t keep this promise.")])
        }, showing: "d29"
    )
    .padding(NudgeSpace.l).background(NudgeColor.sky)
}
