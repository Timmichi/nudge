import Foundation
import Testing

@testable import Nudge

/// ✓ on the small tray replaces the ping the time picker opened on (from /code-review). Break: working out the ping
/// again at ✓, so a ping whose time passed while the picker was open is kept, and the next one is replaced and lost.
@MainActor struct TrayPickingTests {
    @Test func checkReplacesThePingItOpenedOn() throws {
        let ten = ReminderItem.Ping(day: "2026-12-14", time: "10:00")
        let six = ReminderItem.Ping(day: "2026-12-14", time: "18:00")
        let gym = ReminderItem(
            id: "r1", friendId: nil, what: "Gym", details: "", happensOn: nil, day: "2026-12-14", pings: [ten, six],
            daysLate: nil)
        // Opened a minute before 10 AM; ✓ comes after it, when the first still to come is 6 PM.
        let opened = try #require(ReminderWords.moment(ten)).addingTimeInterval(-60)
        let picking = try #require(TrayPicking(opening: gym, part: .time, now: opened))
        let eleven = ReminderItem.Ping(day: "2026-12-14", time: "11:00")
        #expect(picking.pings(with: eleven) == [eleven, six])
    }
}
