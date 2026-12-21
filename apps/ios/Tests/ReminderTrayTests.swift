import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Today's reminders tray (specs/012-reminders, spec 4 and 5, "Smaller rules"): what a row says, ticking (and "Keep
/// your reminder for…?"), "Still need it?" and Undo, against a fake server. Monday Dec 14 2026.
@MainActor struct ReminderTrayTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    // Spec "Smaller rules": This weekend is the coming Saturday (on a Saturday or Sunday, the next one); Next week is
    // next Monday. Break: This weekend on a Saturday giving today, or Next week on a Sunday skipping tomorrow's Monday.
    @Test func newDaysDates() {
        #expect(ReminderNewDay.tomorrow.day(from: "2026-12-14") == "2026-12-15")
        #expect(ReminderNewDay.thisWeekend.day(from: "2026-12-14") == "2026-12-19")
        #expect(ReminderNewDay.nextWeek.day(from: "2026-12-14") == "2026-12-21")
        #expect(ReminderNewDay.thisWeekend.day(from: "2026-12-19") == "2026-12-26")
        #expect(ReminderNewDay.thisWeekend.day(from: "2026-12-20") == "2026-12-26")
        #expect(ReminderNewDay.nextWeek.day(from: "2026-12-20") == "2026-12-21")
        #expect(ReminderNewDay.nextWeek.day(from: "2026-12-19") == "2026-12-21")
        #expect(ReminderNewDay.noDayYet.day(from: "2026-12-14") == nil)
    }

    // Spec 2 and 4: a row shows its time, or its day when that isn't today ("Sun"). Today's time is the next ping still
    // to come; a 1 AM Tuesday ping is Monday's (the day ends at 3 AM). Break: Sam's photos showing "6 PM" though it's
    // Sunday's, or a ping already gone by showing over the one still to come.
    @Test func aRowsTimeOrDay() throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "18:00"), ("2026-12-18", "09:00")])
        #expect(ReminderWords.when(photos, today: "2026-12-14", now: tenAM) == "Sun")
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "09:00"), ("2026-12-14", "18:00")])
        #expect(ReminderWords.when(gym, today: "2026-12-14", now: tenAM) == "6 PM")
        let bins = reminder(day: "2026-12-14", pings: [("2026-12-15", "01:00")])
        #expect(ReminderWords.when(bins, today: "2026-12-14", now: tenAM) == "1 AM")
    }

    // Spec 4: ticking one with a ping still to come asks "Keep your reminder for Fri 9 AM?" and sends nothing; Keep it
    // leaves it as it is. Break: the tick marking it done at once, so Friday's ping never comes.
    @Test func tickingWithAPingToComeAsksFirst() async throws {
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00"), ("2026-12-18", "09:00")])
        let (store, server) = await store(with: [photos], then: [])
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        #expect(store.tick(photos, now: tenAM) == false)
        guard case .keepReminder(_, let ping) = store.sheet else {
            Issue.record("no question")
            return
        }
        #expect(KeepReminderSheet.words(ping, today: "2026-12-14") == "Fri 9 AM")
        #expect(server.requests.count == 1)
    }

    // The question names a ping as the tray's row does: 1 AM on Tuesday is still Monday's Nudge day, so "1 AM". Break:
    // the question comparing calendar days, asking about "tomorrow at 1 AM" while the row says "1 AM".
    @Test func theQuestionNamesAPingAfterMidnightAsTheRowDoes() {
        let late = ReminderItem.Ping(day: "2026-12-15", time: "01:00")
        #expect(KeepReminderSheet.words(late, today: "2026-12-14") == "1 AM")
        // Saturday 1 AM is still Friday's day, as the row would say.
        #expect(KeepReminderSheet.words(.init(day: "2026-12-19", time: "01:00"), today: "2026-12-14") == "Fri 1 AM")
        #expect(
            KeepReminderSheet.words(.init(day: "2026-12-15", time: "09:00"), today: "2026-12-14") == "tomorrow at 9 AM")
    }

    // Spec 4 and 5: a tick with nothing still to come leaves the tray at once with the Undo pill; Undo sends the same
    // action id back and it returns. Break: Undo going to the bubbles' route, or the row staying while it saves.
    @Test func tickThenUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "09:00")])
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: true), Self.today([]), Self.answer(done: false), Self.today([gym])])
        await store.markDone(gym)
        #expect(store.board?.reminders.isEmpty == true)
        #expect(store.pill?.kind == .note("Done", detail: "Gym"))
        let undo = try #require(store.pill?.undo)
        await store.undo(undo)

        let paths = server.requests.map { $0.path ?? "" }
        #expect(paths.contains("/v1/reminders/r1/done"))
        #expect(paths.contains("/v1/reminders/r1/undo"))
        #expect(server.bodies[1] == server.bodies[3])
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // Spec 5: New day › This weekend sends the coming Saturday (worked out from Today's day); No day yet sends none.
    // Break: sending the phone's own date, or "this_weekend" words the route doesn't take.
    @Test func newDaySendsTheDay() async throws {
        let late = reminder(day: "2026-12-11", pings: [("2026-12-11", "09:00")], daysLate: 3)
        let (store, server) = await store(
            with: [late], then: [Self.answer(done: false), Self.today([]), Self.answer(done: false), Self.today([])])
        await store.newDay(late, .thisWeekend)
        #expect(store.pill?.kind == .note("Moved to Sat", detail: "Gym"))
        await store.newDay(late, .noDayYet)
        let first = try #require(json(server.bodies[1]))
        #expect(first["day"] as? String == "2026-12-19")
        let second = try #require(json(server.bodies[3]))
        #expect(second["day"] == nil || second["day"] is NSNull)
    }

    // Spec 11: a deleted reminder can come back; the pill's Undo restores it. Break: Undo sending the answers' undo,
    // which the server refuses for a delete.
    @Test func deleteThenUndoRestores() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, server) = await store(
            with: [gym], then: [.json(.noContent, ""), Self.today([]), Self.answer(done: false), Self.today([gym])])
        await store.delete(gym)
        #expect(store.board?.reminders.isEmpty == true)
        await store.undo(try #require(store.pill?.undo))
        #expect(server.requests.last(where: { $0.method == .post })?.path == "/v1/reminders/r1/restore")
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // MARK: Helpers

    private func reminder(day: String?, pings: [(String, String)], daysLate: Int? = nil) -> ReminderItem {
        ReminderItem(
            id: "r1", friendId: nil, what: "Gym", details: "", happensOn: nil, day: day,
            pings: pings.map { .init(day: $0.0, time: $0.1) }, daysLate: daysLate)
    }

    private func store(with reminders: [ReminderItem], then answers: [FakeServer.Answer]) async -> (
        TodayStore, FakeServer
    ) {
        let server = FakeServer([Self.today(reminders)] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        return (store, server)
    }

    private static func today(_ reminders: [ReminderItem]) -> FakeServer.Answer {
        let rows = reminders.map { r in
            let pings = r.pings.map { #"{"day":"\#($0.day)","time":"\#($0.time)","sent":false}"# }
            return #"{"id":"\#(r.id)","friendId":null,"what":"\#(r.what)","details":"","happensOn":null,"#
                + #""day":"\#(r.day ?? "")","pings":[\#(pings.joined(separator: ","))],"promiseId":null,"#
                + #""on":true,"done":false,"daysLate":\#(r.daysLate.map(String.init) ?? "null")}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-14","name":"Mon","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"reminders":[\#(rows.joined(separator: ","))]}"#)
    }

    private static func answer(done: Bool) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"id":"r1","friendId":null,"what":"Gym","details":"","happensOn":null,"day":"2026-12-14","#
                + #""pings":[],"promiseId":null,"on":true,"done":\#(done)}"#)
    }

    private func json(_ body: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
    }
}
