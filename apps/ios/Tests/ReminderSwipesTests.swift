import Foundation
import HTTPTypes
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Quick swipes in the tray (specs/012-reminders, point 4: "The latest swipe always wins and shows at once"; Tim,
/// 2026-12-23) against a server that answers only when the test says so.
@MainActor struct ReminderSwipesTests {
    private let clock = ManualClock()
    private let server = SlowReminders()

    // Tim's recording: swiped to done and straight back while the tick saves, the row is back at once and stays back.
    // Break: the swipe back ignored, sent alongside the tick, or the row under Done again when a read of Today made
    // before it lands; the tick's "Done · Undo" coming up for a reminder that isn't done.
    @Test func swipedBackWhileItsTickSavesItStaysBack() async throws {
        let (store, gym, _) = try await tray()
        async let tick: Void = store.markDone(gym)
        await server.asked("POST r1/done")
        #expect(done(store) == ["r1": true, "r2": false])
        async let read: Void = store.load()
        await server.asked("GET today")
        async let back: Void = store.notDone(gym)
        #expect(await eventually { done(store)["r1"] == false })
        #expect(!server.log.contains("POST r1/not-done"))

        // The read has it done.
        server.answer("GET today")
        await read
        #expect(done(store)["r1"] == false)
        server.answer("POST r1/done")
        await server.asked("POST r1/not-done")
        #expect(done(store)["r1"] == false && store.pill == nil)
        server.answerAll()
        _ = await (tick, back)
        await server.quiet()
        #expect(done(store)["r1"] == false && store.pill == nil)
        #expect(server.done["r1"] == false)
    }

    // There and back and there again before the first answer: one tick is all the server needs, with its Undo, which is
    // instant and can be ticked straight over. Break: a request for every swipe, no Undo, an Undo the server refuses
    // (another tick's id), or the row waiting for the server when Undo is tapped.
    @Test func thereAndBackAndThereAgainIsOneTickWithItsUndo() async throws {
        let (store, gym, _) = try await tray()
        async let first: Void = store.markDone(gym)
        await server.asked("POST r1/done")
        async let second: Void = store.notDone(gym)
        #expect(await eventually { done(store)["r1"] == false })
        async let third: Void = store.markDone(gym)
        #expect(await eventually { done(store)["r1"] == true })
        server.answerAll()
        _ = await (first, second, third)
        #expect(server.log.filter { $0.hasPrefix("POST") } == ["POST r1/done"])
        #expect(store.pill?.kind == .note("Done", detail: "Gym"))

        let undo = try #require(store.pill?.undo)
        server.holdAll()
        async let undoing: Void = store.undo(undo)
        #expect(await eventually { done(store)["r1"] == false && store.pill == nil })
        await server.asked("POST r1/undo")
        #expect(server.done["r1"] == false, "The server took the Undo")
        async let again: Void = store.markDone(gym)
        #expect(await eventually { done(store)["r1"] == true })
        server.answerAll()
        _ = await (undoing, again)
        await server.quiet()
        #expect(done(store)["r1"] == true && server.done["r1"] == true)
    }

    // A read of Today that began before the swipe, landing while the tick is on its way, or once it's saved. Break:
    // either flipping the row back to do.
    @Test(arguments: [false, true])
    func aReadOfTodayFromBeforeNeverFlipsTheRow(saved: Bool) async throws {
        let (store, gym, _) = try await tray()
        async let before: Void = store.load()
        await server.asked("GET today")
        async let tick: Void = store.markDone(gym)
        await server.asked("POST r1/done")
        if saved {
            server.answer("POST r1/done")
            #expect(await eventually { store.pill?.kind == .note("Done", detail: "Gym") })
        }
        server.answer("GET today")
        await before
        #expect(done(store)["r1"] == true)
        server.answerAll()
        await tick
        #expect(done(store)["r1"] == true)
    }

    // Offline, swiped to done and back: the row ends as the server has it, and Try again sends the last swipe only.
    // Then a tick that can't be saved goes back to do, and Try again ticks it at once. Break: Try again sending the
    // first swipe, so a reminder brought back is ticked, or the row left as if saved.
    @Test func tryAgainSendsTheLastSwipe() async throws {
        let (store, gym, _) = try await tray()
        server.lost = ["r1"]
        async let tick: Void = store.markDone(gym)
        await clock.waitForSleepers(dueWithin: .seconds(1))
        async let back: Void = store.notDone(gym)
        #expect(await eventually { done(store)["r1"] == false })
        await letRetriesRun(4)
        _ = await (tick, back)
        #expect(await eventually { store.pill?.kind == .couldntSave })
        #expect(done(store)["r1"] == false)

        server.lost = []
        server.answerAll()
        await store.tryAgain()
        #expect(server.log.filter { $0.hasPrefix("POST") } == ["POST r1/not-done"])

        server.lost = ["r1"]
        async let tickAgain: Void = store.markDone(gym)
        #expect(await eventually { done(store)["r1"] == true })
        await letRetriesRun(2)
        await tickAgain
        #expect(done(store)["r1"] == false && store.pill?.kind == .couldntSave)
        server.lost = []
        server.holdAll()
        async let trying: Void = store.tryAgain()
        #expect(await eventually { done(store)["r1"] == true })
        server.answerAll()
        await trying
        #expect(server.done["r1"] == true)
    }

    // Two reminders swiped one after the other don't wait for each other. Break: the second swipe held up by the first.
    @Test func twoRemindersDontWaitForEachOther() async throws {
        let (store, gym, milk) = try await tray()
        async let first: Void = store.markDone(gym)
        await server.asked("POST r1/done")
        async let second: Void = store.markDone(milk)
        await server.asked("POST r2/done")
        #expect(done(store) == ["r1": true, "r2": true])
        server.answerAll()
        _ = await (first, second)
        #expect(done(store) == ["r1": true, "r2": true])
        #expect(server.done == ["r1": true, "r2": true])
    }

    // Brought back while its tick saves, then deleted or moved to a new day: gone at once, and sent after both swipes, so
    // its Undo brings it back to do. Break: the delete getting there first, so a swipe is refused ("Couldn't save that")
    // for something that went fine; the swipe back lost, so Undo brings it back done; New day's Undo refused.
    @Test(arguments: [true, false])
    func whatIsDoneNextGoesAfterTheSwipes(deletes: Bool) async throws {
        let (store, gym, _) = try await tray()
        async let tick: Void = store.markDone(gym)
        await server.asked("POST r1/done")
        async let back: Void = store.notDone(gym)
        #expect(await eventually { done(store)["r1"] == false })
        async let next: Void = leave(gym, in: store, deleted: deletes)
        #expect(await eventually { done(store) == ["r2": false] })
        server.answer("POST r1/done")
        await server.asked("POST r1/not-done")
        #expect(store.pill == nil)
        server.answerAll()
        _ = await (tick, back, next)
        #expect(
            server.log.filter { !$0.hasPrefix("GET") }
                == ["POST r1/done", "POST r1/not-done", deletes ? "DELETE r1" : "POST r1/new-day"])
        await store.undo(try #require(store.pill?.undo))
        #expect(done(store) == ["r1": false, "r2": false])
        #expect(store.pill == nil)
    }

    // Gym's tick can't be saved, but it was swiped back meanwhile. Break: "Couldn't save" for a swipe that no longer
    // counts, taking the place of the Undo of what was deleted since.
    @Test func anOldSwipeThatFailsSaysNothing() async throws {
        let (store, gym, milk) = try await tray()
        server.answerAll()
        server.lost = ["r1"]
        async let tick: Void = store.markDone(gym)
        await clock.waitForSleepers(dueWithin: .seconds(1))
        async let back: Void = store.notDone(gym)
        #expect(await eventually { done(store)["r1"] == false })
        await store.delete(milk)
        #expect(store.pill?.undo?.reminder == .delete)
        await letRetriesRun(2)
        await clock.waitForSleepers(dueWithin: .seconds(1))
        #expect(store.pill?.undo?.reminder == .delete)
        server.lost = []
        await letRetriesRun(1)
        _ = await (tick, back)
        await server.quiet()
    }

    // Offline, a tick that couldn't be saved, then a delete or a new day that couldn't either: Try again does what you
    // did last, and only that. Break: the tick sent, and what came after it forgotten.
    @Test(arguments: [true, false])
    func tryAgainDoesWhatYouDidLast(deletes: Bool) async throws {
        let (store, gym, _) = try await tray()
        server.answerAll()
        server.lost = ["r1"]
        async let tick: Void = store.markDone(gym)
        await letRetriesRun(2)
        await tick
        async let next: Void = leave(gym, in: store, deleted: deletes)
        await letRetriesRun(2)
        await next
        #expect(store.pill?.kind == .couldntSave)
        server.lost = []
        await store.tryAgain()
        #expect(server.log.filter { !$0.hasPrefix("GET") } == [deletes ? "DELETE r1" : "POST r1/new-day"])
    }

    // MARK: Helpers

    /// Today with Gym (r1) and Milk (r2) to do, and from here on a server that holds every answer.
    private func tray() async throws -> (TodayStore, ReminderItem, ReminderItem) {
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), clock: clock, retryPause: .seconds(1))
        server.answerAll()
        await store.load()
        server.holdAll()
        let rows = try #require(store.board?.reminders)
        try #require(rows.count == 2)
        return (store, rows[0], rows[1])
    }

    private func done(_ store: TodayStore) -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: (store.board?.reminders ?? []).map { ($0.id, $0.done) })
    }

    private func leave(_ gym: ReminderItem, in store: TodayStore, deleted: Bool) async {
        if deleted { await store.delete(gym) } else { await store.newDay(gym, .tomorrow) }
    }

    /// The quiet tries again after a save that got no answer, one second apart.
    private func letRetriesRun(_ count: Int) async {
        for _ in 0..<count {
            await clock.waitForSleepers(dueWithin: .seconds(1))
            clock.advance(by: .seconds(1))
        }
    }
}

/// The server's reminders, changed as each request arrives and answered when the test says so: done, not done, and an
/// Undo only for the latest tick (apps/api, reminders/answers.ts).
private final class SlowReminders: ClientTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var rows = ["r1": false, "r2": false]
    private var lastAction: [String: String] = [:]
    private var arrived: [String] = []
    private var waiting: [(name: String, wake: CheckedContinuation<Void, Never>)] = []
    private var holding = false
    private var unreachable: Set<String> = []
    private var deleted: [String: Bool] = [:]

    /// What each reminder is on the server.
    var done: [String: Bool] { lock.withLock { rows } }
    /// The requests that arrived, oldest first: "POST r1/done".
    var log: [String] { lock.withLock { arrived } }
    /// Reminders whose requests never reach it.
    var lost: Set<String> {
        get { lock.withLock { unreachable } }
        set { lock.withLock { unreachable = newValue } }
    }

    func holdAll() { lock.withLock { holding = true } }

    /// Answers what's waiting, and everything from here on at once.
    func answerAll() {
        let all = lock.withLock {
            holding = false
            defer { waiting = [] }
            return waiting
        }
        for request in all { request.wake.resume() }
    }

    /// Answers the oldest `name` waiting.
    func answer(_ name: String) {
        let wake = lock.withLock {
            waiting.firstIndex { $0.name == name }.map { waiting.remove(at: $0).wake }
        }
        if wake == nil { Issue.record("\(name) isn't waiting") }
        wake?.resume()
    }

    /// Waits until `name` has arrived and is waiting for its answer.
    func asked(_ name: String) async {
        let came = await eventually { lock.withLock { waiting.contains { $0.name == name } } }
        if !came { Issue.record("\(name) never came") }
    }

    /// Waits until nothing more arrives.
    func quiet() async {
        var seen = -1
        while seen != log.count {
            seen = log.count
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let sent = if let body { try await String(collecting: body, upTo: 10_000) } else { "{}" }
        let fields = try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: String]
        let path = (request.path ?? "").split(separator: "/").dropFirst(request.method == .get ? 1 : 2)
        let name = "\(request.method) \(path.joined(separator: "/"))"
        guard !lost.contains(path.first.map(String.init) ?? "") else { throw URLError(.notConnectedToInternet) }
        let (status, json) = lock.withLock {
            arrived.append(name)
            return take(path.map(String.init), action: fields?["actionId"])
        }
        if lock.withLock({ holding }) {
            await withCheckedContinuation { wake in lock.withLock { waiting.append((name, wake)) } }
        }
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }

    private func take(_ path: [String], action: String?) -> (HTTPResponse.Status, String) {
        let id = path[0]
        guard id != "today" else {
            return (
                .ok,
                #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-14","name":"Mon","bubbles":[],"#
                    + #""friends":[],"done":0,"total":0}],"reminders":["#
                    + rows.keys.sorted().map(row).joined(separator: ",") + "]}"
            )
        }
        if path.last == "restore" { rows[id] = deleted[id] }
        guard rows[id] != nil else { return (.notFound, #"{"error":"not_found"}"#) }
        switch path.dropFirst().first {
        case "restore": break
        case nil:
            deleted[id] = rows[id]
            rows[id] = nil
            return (.noContent, "")
        case "undo":
            guard lastAction[id] == action else { return (.conflict, #"{"error":"nothing_to_undo"}"#) }
            rows[id] = false
        case let answer:
            rows[id] = answer == "done"
            lastAction[id] = action
        }
        return (.ok, row(id))
    }

    private func row(_ id: String) -> String {
        #"{"id":"\#(id)","friendId":null,"what":"\#(id == "r1" ? "Gym" : "Milk")","details":"","happensOn":null,"#
            + #""day":"2026-12-14","pings":[],"promiseId":null,"on":true,"done":\#(rows[id] == true),"daysLate":null}"#
    }
}
