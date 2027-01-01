import NudgeUI
import SwiftUI

/// The page's flame side, from GET /v1/streak (specs/008-stars-streak, "The API"): the flame's days, the best, the next
/// day it changes colour, and this month.
struct StreakRead: Sendable {
    let days: Int
    let best: Int
    let nextMilestone: Int
    /// What the flame did on each day of the month ("2026-12-08"); a day with nothing isn't counted yet.
    let month: [String: StreakDay.Result]

    /// The month `today` is in ("2026-12-15" reads 2026-12), so the rows always match the month drawn, even when the
    /// server's day has moved on (open across 3 AM on the 1st). nil when the read failed.
    static func load(from api: Client, today: String) async -> StreakRead? {
        guard let output = try? await api.getStreak(query: .init(month: String(today.prefix(7)))),
            case .ok(let ok) = output, case .json(let body) = ok.body
        else { return nil }
        var month: [String: StreakDay.Result] = [:]
        for row in body.month {
            switch row.change {
            case .grew: month[row.day] = .grew
            case .paused: month[row.day] = .paused
            case .out: month[row.day] = .out
            case nil: break
            }
        }
        return StreakRead(days: body.days, best: body.best, nextMilestone: body.nextMilestone, month: month)
    }

    /// "1 day", "41 days".
    static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }

    /// The tiles under the rule, label and value: the longest the flame has been, and the next day it changes colour.
    var tiles: [(label: String, value: String)] {
        [("Longest flame", Self.days(best)), ("Next milestone", Self.days(nextMilestone))]
    }

    /// The month `today` is in, a cell per day, with the gap before the 1st for a week starting on `firstWeekday`
    /// (1 is Sunday, as in `Calendar`).
    static func grid(
        today: String, firstWeekday: Int, month: [String: StreakDay.Result]
    ) -> (leading: Int, days: [StreakDay]) {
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
                date: LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day()))
        }
        return (leading, days)
    }
}

/// The page's stars side, from GET /v1/stars (specs/008-stars-streak, "The API"): your total, this week against its
/// limit, and what each kind is worth.
struct StarsRead: Sendable {
    let total: Int
    let week: Int
    let weekLimit: Int
    /// Each kind and its stars, in the main spec's order (text 10 first, meet up 40 last).
    let values: [(kind: CountsAs, stars: Int)]

    /// All you have is the 100 for your first friend (spec 008, "Stars"), so the page says what it's for. They count
    /// toward no week, so any star you earn changes one of the two numbers.
    static func onlyTheStart(total: Int, week: Int) -> Bool { total == 100 && week == 0 }

    /// nil when the read failed.
    static func load(from api: Client) async -> StarsRead? {
        guard let output = try? await api.getStars(), case .ok(let ok) = output, case .json(let body) = ok.body
        else { return nil }
        let v = body.values
        return StarsRead(
            total: body.total, week: body.week, weekLimit: body.weekLimit,
            values: [
                (.text, v.text), (.call, v.call), (.meetUp, v.meet_up), (.play, v.play), (.give, v.give),
                (.help, v.help), (.thinkOfThem, v.think_of_them),
            ])
    }
}

/// The flame and stars page (board "After you tap the flame" and "After you tap the stars"; tap the pill at the top of
/// Today): the two tiles, and under them the picked one's side. The flame's is this month's days, who is late over the
/// rule, the best and the next milestone. The stars' is this week against its limit, where your first 100 came from
/// while they're all you have, what each kind is worth and the promise bonus.
struct StreakAndStarsSheet: View {
    let api: Client
    /// Today's date from the server ("2026-12-15"): the month shown, and the day ringed.
    let today: String
    /// The flame as Today has it: who is late, and how long.
    var flame: Flame? = nil
    /// Late friends whose missed promise is still open.
    var promised: Set<String> = []
    /// No friend has a rhythm, so no day can start a new flame.
    var noRhythms = false
    /// A friend's name by id.
    var name: (String) -> String? = { _ in nil }
    /// The side of the pill that was tapped.
    var opensOn: StreakStarsSide = .streak
    /// The button once the flame is out: open what's waiting for this friend, or Today when several are late.
    var onNext: (FlameOut.Next) -> Void = { _ in }
    @State private var read: (streak: StreakRead, stars: StarsRead)?
    @State private var failed = false
    @Environment(\.waysToCatchUp) private var ways

    var body: some View {
        NudgeSheet {
            if let read {
                // Today can be older than the number read here: a flame with days isn't out.
                let flame = read.streak.days > 0 && flame?.state == .out ? Flame(state: .going) : flame
                StreakStarsPage(
                    streak: read.streak.days, stars: read.stars.total, flame: flame?.state,
                    daysLate: flame?.daysLate ?? 0, outSince: flame?.outSince, opensOn: opensOn
                ) {
                    month(read.streak)
                    if let out = flame?.out(
                        today: today, promised: promised, noRhythms: noRhythms, name: name)
                    {
                        FlameOutCard(out.title, words: out.words, button: out.button?.title) {
                            if let next = out.button?.next { onNext(next) }
                        }
                    } else {
                        let card = (flame ?? Flame(state: .going)).card(today: today, promised: promised, name: name)
                        RuleCard(card.title, words: card.words, systemImage: "flame", tint: NudgeColor.maroon)
                    }
                    StatTiles(read.streak.tiles.map { .init($0.label, $0.value) })
                } starsSide: {
                    StarsWeek(week: read.stars.week, limit: read.stars.weekLimit)
                    if StarsRead.onlyTheStart(total: read.stars.total, week: read.stars.week) {
                        RuleCard(
                            "100 stars to start", words: "For adding your first friend.",
                            systemImage: "person.badge.plus")
                    }
                    StarValues(
                        "Stars for each",
                        rows: read.stars.values.filter { ways.contains($0.kind) }.map {
                            .init(systemImage: $0.kind.systemImage, title: $0.kind.title, stars: $0.stars)
                        })
                    RuleCard(
                        promise: "Keep a promise: 10 more",
                        words: "When you promised it on an earlier day. The biggest thing you do for a friend each day "
                            + "is what counts.")
                }
            } else if failed {
                Text("Couldn’t load your flame and stars. Close this and try again.").font(NudgeFont.textStrong)
                    .foregroundStyle(NudgeColor.ink).frame(maxWidth: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } footer: {
            EmptyView()
        }
        .task {
            async let streak = StreakRead.load(from: api, today: today)
            async let stars = StarsRead.load(from: api)
            if let streak = await streak, let stars = await stars { read = (streak, stars) } else { failed = true }
        }
    }

    private func month(_ read: StreakRead) -> some View {
        let calendar = Calendar.current
        let grid = StreakRead.grid(today: today, firstWeekday: calendar.firstWeekday, month: read.month)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let weekdays = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        return StreakMonth(
            name: LocalDay.words(today, .dateTime.month(.wide)), legend: true, weekdays: weekdays,
            leading: grid.leading, days: grid.days)
    }
}
