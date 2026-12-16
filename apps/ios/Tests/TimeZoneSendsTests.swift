import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// A delete and the time-zone sends never overlap: PUT /v1/me makes the account if it's missing, so a PUT that lands
/// after DELETE /v1/me would bring a deleted account back (CodeRabbit on #87; spec F1, flow 4).
@MainActor struct TimeZoneSendsTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    // Break: starting DELETE without waiting for the PUT under way lets the PUT remake the account.
    @Test func aDeleteWaitsForTheSendUnderWay() async {
        let server = SlowPutServer(gated: true)
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        let send = sends.start { await AccountSync.send(timeZone: "Europe/Paris", to: api) }
        while await server.events.isEmpty { await Task.yield() }

        sends.stop()
        let deleting = Task { @MainActor in
            await sends.waitForSends()
            return await AccountDeletion.delete(using: api, appleCode: nil)
        }
        // The PUT is held, so a correct delete can't start however long this is; one that didn't wait shows up here.
        try? await Task.sleep(for: .milliseconds(300))
        #expect(await !server.events.contains("DELETE started"))
        await server.release()

        #expect(await deleting.value == .deleted)
        #expect(await server.events == ["PUT started", "PUT answered", "DELETE started"])
        if let send { #expect(await sends.answer(of: send) == nil) }
    }

    // Break: sends overlapping lets a slow older zone reach the server after a newer one, which then keeps the old zone.
    @Test func sendsGoOutOneAtATimeInOrder() async {
        let server = SlowPutServer(putDelays: [.milliseconds(300), .milliseconds(10)])
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        let losAngeles = sends.start { await AccountSync.send(timeZone: "America/Los_Angeles", to: api) }
        let newYork = sends.start { await AccountSync.send(timeZone: "America/New_York", to: api) }
        _ = await (losAngeles?.value, newYork?.value)

        #expect(await server.zones == ["America/Los_Angeles", "America/New_York"])
        #expect(await server.events == ["PUT started", "PUT answered", "PUT started", "PUT answered"])
    }

    // Break: waiting only for the newest send lets an older PUT, still on its way, remake the deleted account.
    @Test func aDeleteWaitsForEverySendUnderWay() async {
        let server = SlowPutServer()
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        _ = sends.start { await AccountSync.send(timeZone: "Europe/Paris", to: api) }
        _ = sends.start { await AccountSync.send(timeZone: "Europe/Paris", to: api) }

        await sends.stopAndWait()
        #expect(await AccountDeletion.delete(using: api, appleCode: nil) == .deleted)

        #expect(
            await server.events == ["PUT started", "PUT answered", "PUT started", "PUT answered", "DELETE started"])
    }

    // Break: an old send's answer arriving during a delete would swap Settings (and its delete sheet) for another screen.
    @Test func aSendThatFinishesAfterADeleteStartedAnswersNothing() async {
        let server = SlowPutServer(gated: true)
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        let send = sends.start { await AccountSync.send(timeZone: "Europe/Paris", to: api) }
        while await server.events.isEmpty { await Task.yield() }

        sends.stop()
        await server.release()
        if let send { #expect(await sends.answer(of: send) == nil) }
    }

    // Break: never resuming would stop time-zone updates for good after you close Apple's sheet.
    @Test func sendsCarryOnAfterResuming() async {
        let server = SlowPutServer()
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        sends.stop()
        #expect(sends.resume())

        #expect(await sends.send { await AccountSync.send(timeZone: "Europe/Paris", to: api) } == .ready)
    }

    // Break: resuming after a DELETE that may have removed rows would let the next PUT make the account again.
    @Test func noResumingOnceADeleteMayHaveRemovedRows() async {
        let server = SlowPutServer()
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        sends.seal()

        #expect(sends.resume() == false)
        #expect(await sends.send { await AccountSync.send(timeZone: "Europe/Paris", to: api) } == nil)
        #expect(await server.events.isEmpty)
    }

    // Break: a send after the delete started (the app coming to the front, say) would make the account again.
    @Test func noSendOnceStopped() async {
        let server = SlowPutServer()
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let sends = TimeZoneSends()
        await sends.stopAndWait()

        #expect(await sends.send { await AccountSync.send(timeZone: "Europe/Paris", to: api) } == nil)
        #expect(await server.events.isEmpty)
    }
}

/// A server whose PUT /v1/me takes a moment, and which writes down when each call starts and is answered.
private actor SlowPutServer: ClientTransport {
    private(set) var events: [String] = []
    /// The time zone each PUT sent, in the order they arrived.
    private(set) var zones: [String] = []
    /// How long each PUT takes, in order; the last one repeats.
    private let putDelays: [Duration]
    private var puts = 0

    /// Gated: each PUT waits for `release()` instead of a delay, so a test decides when it's answered.
    private let gated: Bool
    private var held: [CheckedContinuation<Void, Never>] = []
    private var released = false

    init(putDelays: [Duration] = [.milliseconds(200)], gated: Bool = false) {
        self.putDelays = putDelays
        self.gated = gated
    }

    /// Answers the held PUTs, and every later one.
    func release() {
        released = true
        for continuation in held { continuation.resume() }
        held = []
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let method = request.method.rawValue
        events.append("\(method) started")
        var response = HTTPResponse(status: .noContent)
        if request.method == .put {
            if let body, let text = try? await String(collecting: body, upTo: 1000),
                let sent = try? JSONDecoder().decode([String: String].self, from: Data(text.utf8))["timeZone"]
            {
                zones.append(sent)
            }
            if gated {
                if !released { await withCheckedContinuation { held.append($0) } }
            } else {
                let delay = putDelays[min(puts, putDelays.count - 1)]
                puts += 1
                try await Task.sleep(for: delay)
            }
            events.append("PUT answered")
            response = HTTPResponse(status: .ok)
            response.headerFields[.contentType] = "application/json"
            return (response, HTTPBody(#"{"id":"8f3c2a1e","timeZone":"Europe/Paris","agentConsent":false}"#))
        }
        return (response, nil)
    }
}
