import Foundation
import Testing

@testable import Nudge

/// Spec F3, "Order on Today": promises, then what a person sent and birthdays, then rhythm nudges due, then Nudge's
/// other ideas, then no-cost bubbles; within a rank the earliest time, then longest waiting.
struct TodayOrderTests {
    private let nine = Date(timeIntervalSince1970: 9 * 3600)
    private let six = Date(timeIntervalSince1970: 18 * 3600)

    private func item(_ id: String, _ kind: TodayItem.Kind, time: Date? = nil, waiting: Double = 0) -> TodayItem {
        TodayItem(id: id, kind: kind, time: time, waitingSince: Date(timeIntervalSince1970: waiting))
    }

    // Break: ranking by arrival order, or kinds in the wrong order, puts a nudge idea ahead of a promise.
    @Test func kindsComeInTheSpecsOrder() {
        let items = [
            item("idea", .nudgeIdea), item("hello", .noCost), item("rhythm", .rhythmDue),
            item("birthday", .fromSomeone), item("promise", .promise),
        ]
        #expect(TodayOrder.sorted(items).map(\.id) == ["promise", "birthday", "rhythm", "idea", "hello"])
    }

    // Break: ignoring times, or putting untimed first, puts "anytime" ahead of a 9 AM promise.
    @Test func withinARankEarliestTimeFirstThenUntimed() {
        let items = [item("anytime", .promise), item("six", .promise, time: six), item("nine", .promise, time: nine)]
        #expect(TodayOrder.sorted(items).map(\.id) == ["nine", "six", "anytime"])
    }

    // Break: newest-first among untimed bubbles buries the one that has waited longest.
    @Test func untimedTiesGoToWhateverWaitedLongest() {
        let items = [item("new", .nudgeIdea, waiting: 200), item("old", .nudgeIdea, waiting: 100)]
        #expect(TodayOrder.sorted(items).map(\.id) == ["old", "new"])
    }
}
