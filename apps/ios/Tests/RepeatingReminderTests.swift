import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// A reminder that repeats, in Today's tray (specs/016-repeats, rules 1 and 3), against a fake server. Monday Dec 14
/// 2026.
@MainActor struct RepeatingReminderTests {
    private let clock = ManualClock()
    private static let today = "2026-12-14"

    // Picture 5: "Pings 9 AM · Just me · Every day" on its own day; the due day is said when it's another one, or when
    // no ping of today's says it. Break: "Due today" back beside today's ping, or the bins due today showing only the
    // ping they had yesterday.
    @Test func itsRowSaysDueOnlyForAnotherDayOrNoPing() throws {
        let sixAM = try #require(ReminderWords.moment(.init(day: Self.today, time: "06:00")))
        func line(_ day: String, _ pings: [ReminderItem.Ping]) -> (String?, String?) {
            ReminderWords.rowLine(vitamins(day: day, pings: pings), today: Self.today, now: sixAM)
        }
        #expect(line(Self.today, [.init(day: Self.today, time: "09:00")]) == (nil, "Pings 9 AM"))
        #expect(line("2026-12-20", [.init(day: Self.today, time: "09:00")]) == ("Due Sun", "Pings 9 AM"))
        #expect(line(Self.today, []) == ("Due today", nil))
        #expect(line(Self.today, [.init(day: "2026-12-13", time: "18:00")]) == ("Due today", "Pinged Sun 6 PM"))
    }

    // Rule 3's words, with what the server answers to Done. Break: "Next one Mon" for a weekly one a week from now, the
    // time of a ping the day before given as the date's own, or a weekday for a date weeks away.
    @Test(
        arguments: [
            ("2026-12-15", "09:00", "Next one tomorrow at 9 AM"),
            ("2026-12-15", nil, "Next one tomorrow"),
            ("2026-12-15", "18:00 before", "Next one tomorrow"),
            // Tuesday's 1 AM rings on Wednesday by the clock (specs/012-reminders, item 4). Break: "Tuesday", or "tomorrow".
            ("2026-12-15", "01:00 after", "Next one Wednesday at 1 AM"),
            ("2026-12-21", "09:00", "Next one Monday at 9 AM"),
            ("2027-01-05", "09:00", "Next one Tue, Jan 5 at 9 AM"),
            (nil, "09:00", nil),
        ] as [(String?, String?, String?)])
    func whenTheNextOneIs(_ next: String?, _ ping: String?, _ words: String?) {
        let parts = ping?.split(separator: " ").map(String.init) ?? []
        let day = parts.last == "before" ? "2026-12-13" : parts.last == "after" ? "2026-12-15" : Self.today
        var done = vitamins(day: Self.today, pings: parts.first.map { [.init(day: day, time: $0)] } ?? [])
        done.next = next
        #expect(ReminderWords.nextOne(done, today: Self.today) == words)
    }

    // Rule 3: "Done", and under it when it comes back, with Undo; one that has ended says "Done" alone. Break: its own
    // words under Done, as for a reminder that doesn't repeat, or no Undo.
    @Test(arguments: ["2026-12-15", nil])
    func doneSaysWhenTheNextOneIs(_ next: String?) async throws {
        let server = FakeServer([Self.board(done: false), .json(.ok, Self.vitamins(done: true, next: next))])
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), clock: clock, retryPause: .seconds(1))
        await store.load()
        server.today = Self.board(done: true)
        let row = try #require(store.board?.reminders.first)
        #expect(row.repeats == "Every day")
        await store.markDone(row)
        #expect(
            store.pill?.kind
                == .note("Done", detail: next == nil ? nil : "Next one tomorrow at 9 AM", sentence: true))
        #expect(store.pill?.undo?.reminder == .done)
    }

    private func vitamins(day: String, pings: [ReminderItem.Ping]) -> ReminderItem {
        ReminderItem(
            id: "r1", friendId: nil, what: "Take vitamins", details: "", happensOn: nil, day: day, pings: pings,
            repeats: "Every day")
    }

    private static func vitamins(done: Bool, next: String? = nil) -> String {
        #"{"id":"r1","friendId":null,"what":"Take vitamins","details":"","happensOn":null,"day":"2026-12-14","#
            + #""pings":[{"day":"2026-12-14","time":"09:00","sent":true}],"promiseId":null,"on":true,"daysLate":null,"#
            + #""repeat":{"words":"Every day","regularId":"g1"},"done":\#(done)"#
            + (next.map { #","next":"\#($0)"}"# } ?? "}")
    }

    private static func board(done: Bool) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-14","name":"Mon","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"reminders":[\#(vitamins(done: done))]}"#)
    }
}
