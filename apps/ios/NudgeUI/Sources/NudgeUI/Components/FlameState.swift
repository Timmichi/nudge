import SwiftUI

/// How your flame is doing (spec 008, "The flame").
public enum FlameState: Sendable {
    /// Nobody is late: it grows by one a day.
    case going
    /// Someone is 1 or 2 days late: it keeps its number and turns grey.
    case paused
    /// Someone is 3 days late or more: grey, over a 0.
    case out

    /// What VoiceOver says ("22 day flame, paused", "Your flame is out since Tue, Dec 22").
    func spoken(days: Int, outSince: String? = nil) -> String {
        switch self {
        case .going: "\(days) day flame"
        case .paused: "\(days) day flame, paused"
        case .out: outSince.map { "Your flame is out since \($0)" } ?? "Your flame is out"
        }
    }
}

/// The flame going, paused and out: in the pill, and on its page with the month and who is late (board "Flame rules,
/// every step").
public struct FlameStates: View {
    public enum Part: Sendable {
        case pills
        /// The page while Leo is 1 day late.
        case paused
        /// The page once the flame went out, with a long name late.
        case out
    }

    let part: Part

    public init(_ part: Part) { self.part = part }

    private static let rule =
        "Your flame grows every day nobody is late. It pauses for 2 late days and goes out on the third."

    public var body: some View {
        switch part {
        case .pills:
            VStack(alignment: .trailing, spacing: NudgeSpace.m) {
                StreakPill(streak: 22, stars: 340, flame: .going)
                StreakPill(streak: 22, stars: 340, flame: .paused)
                StreakPill(streak: 365, stars: 370, week: (370, 400), flame: .paused)
                StreakPill(streak: 0, stars: 340, flame: .out)
            }
        case .paused:
            page(
                streak: 22, flame: .paused, today: 31, late: "Leo is 1 day late",
                words: Self.rule + " Catch up by Fri, Jan 1 to keep it."
            ) { day in
                day < 7 ? .out : [19, 20, 31].contains(day) ? .paused : .grew
            }
        case .out:
            page(
                streak: 0, flame: .out, today: 22, late: "Christopher-James Montgomery is 3 days late", words: Self.rule
            ) { day in
                day == 22 ? .out : day > 22 ? .notSettled : day > 19 ? .paused : .grew
            }
        }
    }

    private func page(
        streak: Int, flame: FlameState, today: Int, late: String, words: String,
        result: @escaping (Int) -> StreakDay.Result
    ) -> some View {
        StreakStarsPage(
            streak: streak, stars: 370, flame: flame, outSince: flame == .out ? "Tue, Dec 22" : nil
        ) {
            StreakMonth(
                name: "December", legend: true, weekdays: ["S", "M", "T", "W", "T", "F", "S"], leading: 2,
                days: (1...31).map {
                    StreakDay(id: "2026-12-\($0)", number: $0, result: result($0), isToday: $0 == today)
                })
            RuleCard(late, words: words, systemImage: "flame", tint: NudgeColor.maroon)
            StatTiles([.init("Best flame", "41 days"), .init("Next milestone", streak > 6 ? "30 days" : "7 days")])
        } starsSide: {
            EmptyView()
        }
    }
}

#Preview("Flame in the pill") { FlameStates(.pills).padding().nudgeSky() }
#Preview("Flame in the pill, dark") { FlameStates(.pills).padding().nudgeSky().preferredColorScheme(.dark) }
#Preview("Flame paused") { ScrollView { FlameStates(.paused).padding() }.nudgeSoftPage() }
#Preview("Flame paused, dark") {
    ScrollView { FlameStates(.paused).padding() }.nudgeSoftPage().preferredColorScheme(.dark)
}
#Preview("Flame out") { ScrollView { FlameStates(.out).padding() }.nudgeSoftPage() }
#Preview("Flame paused, large text") {
    ScrollView { FlameStates(.paused).padding() }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}
