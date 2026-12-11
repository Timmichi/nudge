import Foundation
import HTTPTypes
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Today's store (specs/005-promises): the pill under the day strip and its 6 s.
@MainActor struct TodayStoreTests {
    private let clock = ManualClock()

    private func store() -> TodayStore {
        TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer([]),
                accessToken: { realToken }),
            clock: clock)
    }

    // Spec F4 6: a pill under the strip goes after 6 s (NudgeMotion.undoWindow), and a newer pill isn't cut short by
    // an older one's time. Break: a pill that stays, leaves early, or takes the next one with it.
    @Test func aPillGoesAfterSixSeconds() async {
        let store = store()
        store.show(.soon)
        await clock.waitForSleepers()
        clock.advance(by: .milliseconds(5900))
        await settle()
        #expect(store.pill?.kind == .soon)
        store.show(.note("Moved to Sat", detail: nil))
        await clock.waitForSleepers(2)
        clock.advance(by: .milliseconds(100))
        await settle()
        #expect(store.pill?.kind == .note("Moved to Sat", detail: nil))
        clock.advance(by: .seconds(6))
        #expect(await eventually { store.pill == nil })
    }

    /// Gives what a clock tick woke 50 ms of real time to run, before checking that something didn't change.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(50))
    }

    /// Whether `condition` comes true within 5 s (real time), checked every millisecond.
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<5000 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return condition()
    }
}

/// Answers each request with the next answer in its list, or as if offline; remembers what it was sent.
final class FakeServer: ClientTransport, @unchecked Sendable {
    enum Answer {
        case json(HTTPResponse.Status, String)
        case offline
    }

    private let lock = NSLock()
    private var queued: [Answer]
    private var sent: [(HTTPRequest, String)] = []

    init(_ answers: [Answer]) { self.queued = answers }

    var answers: [Answer] {
        get { lock.withLock { queued } }
        set { lock.withLock { queued = newValue } }
    }
    var requests: [HTTPRequest] { lock.withLock { sent.map(\.0) } }
    var bodies: [String] { lock.withLock { sent.map(\.1) } }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var text = ""
        if let body { text = try await String(collecting: body, upTo: 10_000) }
        let answer = lock.withLock {
            sent.append((request, text))
            return queued.isEmpty ? Answer.offline : queued.removeFirst()
        }
        guard case .json(let status, let json) = answer else { throw URLError(.notConnectedToInternet) }
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

/// A clock that moves only when a test says so.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (a: Instant, b: Instant) -> Bool { a.offset < b.offset }
    }

    private let lock = NSLock()
    private var current = Instant(offset: .zero)
    private var sleepers: [(deadline: Instant, wake: CheckedContinuation<Void, Never>)] = []

    var now: Instant { lock.withLock { current } }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        await withCheckedContinuation { (wake: CheckedContinuation<Void, Never>) in
            let due = lock.withLock {
                if deadline <= current { return true }
                sleepers.append((deadline, wake))
                return false
            }
            if due { wake.resume() }
        }
    }

    /// Moves time on, waking every sleep that's due.
    func advance(by duration: Duration) {
        let due = lock.withLock {
            current = current.advanced(by: duration)
            let due = sleepers.filter { $0.deadline <= current }.map(\.wake)
            sleepers.removeAll { $0.deadline <= current }
            return due
        }
        for wake in due { wake.resume() }
    }

    /// Waits, in real time (up to 5 s), until `count` sleeps are waiting on this clock: a save reaches its sleep only
    /// after the fake server answered on another thread, which yielding alone doesn't wait for.
    func waitForSleepers(_ count: Int = 1) async {
        for _ in 0..<5000 where lock.withLock({ sleepers.count < count }) {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
}
