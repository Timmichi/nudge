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

    /// The pill once it's saved (Tim, 2026-12-23): the day it moved to, today too, with the time when a ping moved.
    /// Break: a move to today with no pill, so no Undo; or one for a change that moves nothing.
    @Test func thePillSaysWhereItMoved() throws {
        let ping = ReminderItem.Ping(day: "2026-12-16", time: "09:00")
        let book = ReminderItem(
            id: "r1", friendId: nil, what: "Return the library book", details: "", happensOn: "2026-12-16",
            day: "2026-12-16", pings: [ping], daysLate: nil)
        let monday = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        func moved(_ opening: TrayPicking.Opening, to part: TrayPicking.Part) throws -> String? {
            var picking = try #require(TrayPicking(opening: book, part: opening, now: monday))
            picking.part = part
            return picking.movedTo(today: "2026-12-14")
        }
        #expect(try moved(.day, to: .day("2026-12-14")) == "today")
        #expect(try moved(.day, to: .day("2026-12-15")) == "tomorrow")
        #expect(try moved(.day, to: .day("2026-12-17")) == "Thu")
        #expect(try moved(.day, to: .day("2026-12-27")) == "Sun Dec 27")
        #expect(try moved(.day, to: .day("2026-12-16")) == nil)
        #expect(try moved(.time, to: .time(.init(day: "2026-12-14", time: "18:00"))) == "today · 6 PM")
        #expect(try moved(.time, to: .time(.init(day: "2026-12-16", time: "18:00"))) == nil)
        // 1 AM Tuesday is still Monday's day, as the row says.
        #expect(try moved(.time, to: .time(.init(day: "2026-12-15", time: "01:00"))) == "today · 1 AM")
        #expect(try moved(.who, to: .who(nil)) == nil)
    }
}
