import Foundation
import Testing

@testable import Nudge

/// Spec F3, "Order on Today": promises, then what a person sent and birthdays, then rhythm nudges due, then Nudge's
/// other nudges, then no-cost bubbles; within a rank the earliest time, then longest waiting.
struct TodayOrderTests {
    private let nine = Date(timeIntervalSince1970: 9 * 3600)
    private let six = Date(timeIntervalSince1970: 18 * 3600)

    private func item(_ id: String, _ kind: TodayItem.Kind, time: Date? = nil, waiting: Double = 0) -> TodayItem {
        TodayItem(id: id, kind: kind, time: time, waitingSince: Date(timeIntervalSince1970: waiting))
    }

    // Break: ranking by arrival order, or kinds in the wrong order, puts a nudge idea ahead of a promise.
    @Test func kindsComeInTheSpecsOrder() {
        let items = [
            item("other", .otherNudge), item("hello", .noCost), item("rhythm", .rhythmDue),
            item("birthday", .fromSomeone), item("promise", .promise),
        ]
        #expect(TodayOrder.sorted(items).map(\.id) == ["promise", "birthday", "rhythm", "other", "hello"])
    }

    // Break: ignoring times puts the 6 PM promise ahead of the 9 AM one.
    @Test func withinARankEarliestTimeFirst() {
        let items = [item("six", .promise, time: six), item("nine", .promise, time: nine)]
        #expect(TodayOrder.sorted(items).map(\.id) == ["nine", "six"])
    }

    // Break: newest-first among untimed bubbles buries the one that has waited longest.
    @Test func untimedTiesGoToWhateverWaitedLongest() {
        let items = [item("new", .otherNudge, waiting: 200), item("old", .otherNudge, waiting: 100)]
        #expect(TodayOrder.sorted(items).map(\.id) == ["old", "new"])
    }

    // Spec F3: "Given the same data, the order is identical on every load." Break: no last tie-break lets the order
    // the server sent them in decide.
    @Test func sameDataSameOrderWhateverOrderItArrivesIn() {
        let items = [item("b", .otherNudge), item("a", .otherNudge), item("c", .otherNudge)]
        #expect(TodayOrder.sorted(items).map(\.id) == TodayOrder.sorted(items.reversed()).map(\.id))
    }
}
