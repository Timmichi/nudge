import NudgeUI
import SwiftUI

/// What the streak sheet shows, from GET /v1/streak (specs/008-stars-streak, "The API"): the streak, the best, days
/// showed up, the next milestone, and this month's settled days.
struct StreakRead: Sendable {
    let days: Int
    let best: Int
    let daysShowedUp: Int
    let nextMilestone: Int
    /// Each settled day of the month ("2026-12-08"); a day with none isn't settled yet.
    let month: [String: StreakDay.Result]
    /// Everything that made each missed day one, a line each.
    let left: [String: [StreakDay.Left]]

    /// The month `today` is in ("2026-12-15" reads 2026-12), so the rows always match the month drawn, even when the
    /// server's day has moved on (open across 3 AM on the 1st). nil when the read failed.
    static func load(from api: Client, today: String) async -> StreakRead? {
        guard let output = try? await api.getStreak(query: .init(month: String(today.prefix(7)))),
            case .ok(let ok) = output, case .json(let body) = ok.body
        else { return nil }
        var month: [String: StreakDay.Result] = [:]
        var left: [String: [StreakDay.Left]] = [:]
        for row in body.month {
            switch row.result {
            case .showed_up: month[row.day] = .showedUp
            case .quiet: month[row.day] = .quiet
            case .missed:
                month[row.day] = .missed
                left[row.day] = row.leftOpen.map { Self.left($0.title, broken: $0.how == .broken) }
            }
        }
        return StreakRead(
            days: body.days, best: body.best, daysShowedUp: body.daysShowedUp, nextMilestone: body.nextMilestone,
            month: month, left: left)
    }

    /// One thing that made a day a missed one: its title, over what happened to it. A promise that broke (a No in
    /// the check-in, or called off as broken) wasn't kept; anything else was left with no answer when its day closed.
    static func left(_ title: String, broken: Bool) -> StreakDay.Left {
        .init(title, broken ? "You didn’t keep this promise." : "You didn’t answer it.")
    }

    /// "1 day", "41 days".
    static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }

    /// The line under the streak's number ("41 day streak"). Not "in a row": one missed day leaves a streak going.
    /// The total of days showed up is its own tile.
    static let caption = "day streak"

    /// The month's missed days, beside its name; nil for none.
    static func missed(_ count: Int) -> String? {
        count == 0 ? nil : "You missed \(days(count))"
    }

    /// The tiles under the rule, label and value: the longest streak, every day you showed up (streak or not), and
    /// the next streak length that gets a bigger moment.
    var tiles: [(label: String, value: String)] {
        [
            ("Best streak", Self.days(best)),
            ("In all", Self.days(daysShowedUp)),
            ("Next milestone", Self.days(nextMilestone)),
        ]
    }

    /// The month `today` is in, a cell per day, with the gap before the 1st for a week starting on `firstWeekday`
    /// (1 is Sunday, as in `Calendar`).
    static func grid(
        today: String, firstWeekday: Int, month: [String: StreakDay.Result], left: [String: [StreakDay.Left]]
    )
        -> (leading: Int, days: [StreakDay])
    {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let first = String(today.prefix(8)) + "01"
        guard
            let start = try? Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash).parse(first),
            let count = calendar.range(of: .day, in: .month, for: start)?.count
        else { return (0, []) }
        let leading = (calendar.component(.weekday, from: start) - firstWeekday + 7) % 7
        let days = (1...count).map { number in
            let day = String(today.prefix(8)) + String(format: "%02d", number)
            return StreakDay(
                id: day, number: number, result: month[day] ?? .notSettled, isToday: day == today,
                date: LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                left: left[day] ?? [])
        }
        return (leading, days)
    }
}

/// The streak sheet (frame `Sheet/streak`; tap the streak chip): the streak, a row to the stars sheet, this month's days
/// (a flame on each day that added one, a dot on a quiet day, the date alone on a missed one, which lists what made it
/// one when tapped), never miss twice, and the best, days showed up and next milestone.
struct StreakSheet: View {
    let api: Client
    /// Today's date from the server ("2026-12-15"): the month shown, and the day ringed.
    let today: String
    /// The stars in short words ("12.4k").
    let stars: String
    /// The Stars row: opens the stars sheet.
    let onStars: () -> Void
    @State private var read: StreakRead?
    @State private var failed = false

    var body: some View {
        NudgeSheet {
            if let read {
                SheetCount("\(read.days)", caption: StreakRead.caption, label: "\(read.days) \(StreakRead.caption)") {
                    StreakFlame(days: read.days, size: 44)
                }
                starsRow
                month(read)
                RuleCard(
                    "Never miss twice",
                    words: "A day adds 1 when you do something for a friend and answer everything else for your "
                        + "friends. If you leave something for a friend unanswered or break a promise to one, the day "
                        + "is missed and adds nothing. Miss 2 days in a row and your streak starts over. A day when "
                        + "you answer everything but do nothing for anyone doesn’t count either way.",
                    systemImage: "flame")
                StatTiles(read.tiles.map { .init($0.label, $0.value) })
            } else if failed {
                Text("Couldn’t load your streak. Close this and try again.").font(NudgeFont.textStrong).foregroundStyle(
                    NudgeColor.ink
                )
                .frame(maxWidth: .infinity)
                // Its count is Today's, so it stays without the streak.
                starsRow
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } footer: {
            EmptyView()
        }
        .task {
            read = await StreakRead.load(from: api, today: today)
            failed = read == nil
        }
    }

    private var starsRow: some View {
        SettingsGroup { SettingsRow("Stars", value: stars, action: onStars) }
    }

    private func month(_ read: StreakRead) -> some View {
        let calendar = Calendar.current
        let grid = StreakRead.grid(
            today: today, firstWeekday: calendar.firstWeekday, month: read.month, left: read.left)
        let missed = read.month.values.filter { $0 == .missed }.count
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let weekdays = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        return StreakMonth(
            name: LocalDay.words(today, .dateTime.month(.wide)),
            missed: StreakRead.missed(missed),
            weekdays: weekdays, leading: grid.leading, days: grid.days)
    }
}
