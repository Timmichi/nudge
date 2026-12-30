import Foundation
import Testing

@testable import Nudge

/// Changing a date of a promise that repeats (specs/016-repeats, rule 7): Gym with Priya, every Tuesday at 6 PM. The
/// changes wait until its card closes, then a question says for which dates.
@MainActor struct ChangeRepeatTests {
    private let clock = ManualClock()
    private static let tuesday = "2026-12-22"
    private static let monday = "2026-12-28"
    private static let board = StopRepeatingTests.today(
        [StopRepeatingTests.gym("p1", tuesday)], later: [StopRepeatingTests.gym("p2", monday)])
    private static let dateSaved = FakeServer.Answer.json(
        .ok, #"{"bubble":\#(StopRepeatingTests.gym("p1", tuesday)),"changeId":null}"#)

    private func store(then answers: [FakeServer.Answer]) async -> (TodayStore, FakeServer) {
        await StopRepeatingTests.store(Self.board, then: answers, clock: clock)
    }

    /// Opens the card of `id`, makes `change`, and closes it. `swiped`: what closes it.
    private func edit(
        _ store: TodayStore, _ id: String, _ change: (inout PromiseCalls.Fields) -> Void,
        close: (TodayStore, PromiseItem) -> Void = { store, _ in store.sheet = nil }
    ) async throws {
        let promise = try #require(store.board?.days.flatMap(\.open).first { $0.id == id }?.promise)
        store.sheet = .card(.edit(promise))
        let edits = store.editing(id, promise: true, from: .init(promise), repeating: promise)
        var fields = edits.shown
        change(&fields)
        edits.change(fields)
        close(store, promise)
        try await clock.until { store.sheet != nil || store.inPlace[id] == nil }
    }

    /// Answers the question as its buttons do.
    private func answer(_ store: TodayStore, _ id: String, everyDate: Bool) async throws {
        #expect(store.sheet?.id == "change-repeat-\(id)")
        store.inPlace[id]?.answer(everyDate: everyDate)
        store.sheet = nil
        try await clock.until { store.inPlace[id] == nil || store.pill != nil }
    }

    // Each answer goes to its own route, with only what changed. Break: a change going before the question is answered,
    // "Every Tuesday from now" changing one date.
    @Test(arguments: [
        (false, "19:00", #"PATCH /v1/bubbles/p1 {"time":"19:00"}"#),
        (true, "19:00", #"PATCH /v1/regulars/r1 {"time":"19:00"}"#),
    ])
    func eachAnswerSavesForItsDates(everyDate: Bool, time: String, expected: String) async throws {
        let (store, server) = await store(
            then: [everyDate ? StopRepeatingTests.stopped : Self.dateSaved, Self.board, Self.board])
        try await edit(store, "p1") { $0.time = time }
        #expect(server.changes.isEmpty)
        try await answer(store, "p1", everyDate: everyDate)
        #expect(server.changes == [expected])
    }

    // What you empty is taken off every date. Break: an emptied time or place left out, so it's back next week.
    @Test func whatYouEmptyGoesFromEveryDate() async throws {
        let gym = StopRepeatingTests.gym("p1", Self.tuesday)
            .replacingOccurrences(of: #""place":null"#, with: #""place":"Fifth Street""#)
        let board = StopRepeatingTests.today([gym])
        let (store, server) = await StopRepeatingTests.store(
            board, then: [StopRepeatingTests.stopped, board, board], clock: clock)
        try await edit(store, "p1") {
            $0.time = nil
            $0.place = ""
        }
        try await answer(store, "p1", everyDate: true)
        #expect(server.changes == [#"PATCH /v1/regulars/r1 {"remove":["time","place"]}"#])
    }

    // A new day is this date's own. Break: asking about a day moved by itself, or sending it to the repeat.
    @Test func aNewDayIsThisDatesOwn() async throws {
        let (store, server) = await store(then: [Self.dateSaved, Self.board, Self.board])
        try await edit(store, "p2") { $0.day = "2026-12-30" }
        #expect(store.sheet == nil)
        #expect(server.changes == [#"PATCH /v1/bubbles/p2 {"day":"2026-12-30"}"#])

        let (both, bothServer) = await self.store(
            then: [StopRepeatingTests.stopped, Self.board, Self.dateSaved, Self.board])
        try await edit(both, "p2") {
            $0.day = "2026-12-30"
            $0.time = "19:00"
        }
        try await answer(both, "p2", everyDate: true)
        #expect(
            bothServer.changes == [
                #"PATCH /v1/regulars/r1 {"time":"19:00"}"#, #"PATCH /v1/bubbles/p2 {"day":"2026-12-30"}"#,
            ])
    }

    // Cancel, or swiping the question away, leaves the promise as it was. Break: the change saved anyway, now or from
    // the next time its card opens.
    @Test func cancelDropsTheChange() async throws {
        let (store, server) = await store(then: [])
        try await edit(store, "p1") { $0.time = "19:00" }
        #expect(store.sheet?.id == "change-repeat-p1")
        store.sheet = nil
        #expect(store.inPlace["p1"] == nil)
        #expect(server.changes.isEmpty)
    }

    // Calling the date off takes its changes along for this date, with no question. Break: the question over the
    // answer, or the changes lost.
    @Test func anAnswerSavesForThisDateOnly() async throws {
        let calledOff = FakeServer.Answer.json(
            .ok, #"{"bubble":\#(StopRepeatingTests.gym("p2", Self.monday)),"changeId":"c1","askToEnd":false}"#)
        let (store, server) = await store(then: [Self.dateSaved, Self.board, calledOff, Self.board])
        try await edit(
            store, "p2", { $0.time = "19:00" }, close: { store, gym in store.startCallOff(gym, today: Self.tuesday) })
        #expect(server.changes.first == #"PATCH /v1/bubbles/p2 {"time":"19:00"}"#)
        #expect(store.sheet?.id != "change-repeat-p2")
    }

    // A save that fails keeps the change, and Try again sends it for the same dates. Break: Try again on Today's pill
    // changing only this one.
    @Test func tryAgainKeepsTheAnswer() async throws {
        let (store, server) = await store(
            then: [.offline, .offline, .offline, StopRepeatingTests.stopped, Self.board, Self.board])
        try await edit(store, "p1") { $0.time = "19:00" }
        try await answer(store, "p1", everyDate: true)
        #expect(store.pill?.kind == .couldntSaveChange("Gym"))
        await store.tryAgain()
        try await clock.until { store.inPlace["p1"] == nil }
        #expect(server.changes == Array(repeating: #"PATCH /v1/regulars/r1 {"time":"19:00"}"#, count: 4))
    }

    // Opened again while its save is out. Break: "Saved · Undo", which would put back this date and leave the others.
    @Test func openedAgainWhileSavingOffersNoUndo() async throws {
        let (store, _) = await store(then: [StopRepeatingTests.stopped, Self.board, Self.board])
        try await edit(store, "p1") { $0.time = "19:00" }
        let edits = try #require(store.inPlace["p1"])
        edits.answer(everyDate: true)
        edits.reopen()
        try await clock.until { edits.saved.time == "19:00" }
        #expect(edits.line == nil)
    }

    // Moved onto another date of the same repeat: Skip this one, which calls it off at no cost and asks nothing after.
    // Break: "Couldn't save · Try again" for a day that can never work, or the new time lost with the day.
    @Test func aTakenDayOffersToSkip() async throws {
        let taken = FakeServer.Answer.json(.conflict, #"{"error":"same_rule_day"}"#)
        let calledOff = FakeServer.Answer.json(
            .ok, #"{"bubble":\#(StopRepeatingTests.gym("p2", Self.monday)),"changeId":"c1","askToEnd":false}"#)
        let (store, server) = await store(then: [Self.dateSaved, Self.board, taken, Self.board, calledOff, Self.board])
        try await edit(store, "p2") {
            $0.day = "2026-12-29"
            $0.time = "19:00"
        }
        try await answer(store, "p2", everyDate: false)
        guard case .dayTaken(let promise, day: "2026-12-29") = store.sheet else {
            Issue.record("Shows \(store.sheet?.id ?? "nothing")")
            return
        }
        store.skipInstead(promise)
        try await clock.until { store.pill?.undo != nil }
        #expect(
            server.changes == [
                #"PATCH /v1/bubbles/p2 {"time":"19:00"}"#, #"PATCH /v1/bubbles/p2 {"day":"2026-12-29"}"#,
                "POST /v1/bubbles/p2/call-off {}",
            ])
        #expect(store.sheet == nil)
    }
}

extension ManualClock {
    /// Waits for the app's own work, letting a save's quiet retries go.
    @MainActor func until(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() {
            advance(by: .seconds(1))
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(done())
    }
}

extension FakeServer {
    /// What was sent: "PATCH /v1/regulars/r1 {"time":"19:00"}", without an action's id and time.
    var changes: [String] {
        zip(requests, bodies).filter { $0.0.method != .get }.map { request, body in
            var json = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]) ?? [:]
            json["actionId"] = nil
            json["madeAt"] = nil
            let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
            let data = (try? JSONSerialization.data(withJSONObject: json, options: options)) ?? Data()
            return "\(request.method.rawValue) \(request.path ?? "") \(String(decoding: data, as: UTF8.self))"
        }
    }
}
