import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Settings › Notifications (specs/012-reminders, spec 10): the three switches and two times read from GET /v1/me, and
/// each change sent alone with PATCH /v1/me `{ notifications: { … } }`, times as HH:MM on your clock.
@MainActor struct NotificationSettingsTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ transport: StubTransport) -> NotificationSettingsStore {
        NotificationSettingsStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    private static let me =
        #"{"id":"u1","timeZone":"America/New_York","agentConsent":false,"notifications":{"reviewOn":true,"#
        + #""reviewAt":"20:00","stillOpenOn":false,"stillOpenAt":"18:00","checkInWarningOn":true}}"#

    /// The `notifications` of the last body sent.
    private static func sent(_ transport: StubTransport) -> NSDictionary? {
        guard let body = transport.bodies.last?.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else { return nil }
        return json["notifications"] as? NSDictionary
    }

    // Break: the page shows the defaults instead of what you chose (Still open off here), or reads the wrong route.
    @Test func readsYourChoicesFromMe() async {
        let transport = StubTransport(json: Self.me)
        let settings = store(transport)
        await settings.load()
        guard case .loaded(let chosen) = settings.state else {
            Issue.record("expected your choices, got \(settings.state)")
            return
        }
        #expect(chosen.reviewOn && chosen.reviewAt == "20:00")
        #expect(!chosen.stillOpenOn && chosen.stillOpenAt == "18:00")
        #expect(chosen.checkInWarningOn)
        #expect(transport.requests.map(\.path) == ["/v1/me"])
    }

    // Break: turning one switch off sends all five settings, so a change made on another phone meanwhile is undone;
    // or the switch only changes on screen and never reaches the server, so the 6 PM one still comes.
    @Test func aSwitchSendsOnlyItself() async {
        let transport = StubTransport(json: Self.me)
        let settings = store(transport)
        await settings.load()
        await settings.change(.stillOpenOn(true)).value
        guard case .loaded(let chosen) = settings.state else { return }
        #expect(chosen.stillOpenOn)
        #expect(transport.requests.last?.method == .patch)
        #expect(Self.sent(transport) == ["stillOpenOn": true])
    }

    // Break: 8:30 PM goes out as "08:30" (a 12-hour clock), so the evening review comes in the morning.
    @Test func aTimeGoesOutOnTheTwentyFourHourClock() async {
        let transport = StubTransport(json: Self.me)
        let settings = store(transport)
        await settings.load()
        let half8 = NotificationSettingsStore.date("20:30", on: .now)
        #expect(half8.map(NotificationSettingsStore.clock) == "20:30")
        await settings.change(.reviewAt("20:30")).value
        #expect(Self.sent(transport) == ["reviewAt": "20:30"])
    }

    // Break: a time read as "18:00" shows as 6:00 AM, or a minute is lost on the way to the picker.
    @Test func aClockBecomesThatTimeToday() {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9))!
        let six = NotificationSettingsStore.date("18:05", on: day)!
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: six)
        #expect(parts == DateComponents(year: 2026, month: 12, day: 20, hour: 18, minute: 5))
        #expect(NotificationSettingsStore.date("8 PM", on: day) == nil)
    }

    // Break: a change the server refused, or that never reached it (offline), stays on screen as if saved, so you think
    // the 8 PM one is off when it isn't (/code-review: the read after a failed save can fail too).
    @Test(arguments: [(HTTPResponse.Status.badRequest, #"{"error":"bad_request"}"#), (.internalServerError, "")])
    func aChangeThatDidntSaveGoesBack(_ answer: (HTTPResponse.Status, String)) async {
        let server = ScriptedTransport([(.ok, Self.me), answer])
        let settings = NotificationSettingsStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
        await settings.load()
        await settings.change(.reviewOn(false)).value
        #expect(settings.saveFailed)
        guard case .loaded(let chosen) = settings.state else {
            Issue.record("expected your choices, got \(settings.state)")
            return
        }
        #expect(chosen.reviewOn)
    }

    // Break: two quick turns of the wheel (8:05 PM, then 8:10 PM) sent at once, so the server can save them in the
    // other order and send the review at 8:05 while the page shows 8:10 (/code-review).
    @Test func changesSaveOneAfterAnother() async throws {
        let server = HeldFirstPatch(me: Self.me)
        let settings = NotificationSettingsStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
        await settings.load()
        settings.change(.reviewAt("20:05"))
        let second = settings.change(.reviewAt("20:10"))
        while await server.patches.isEmpty { await Task.yield() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await server.patches == ["20:05"])
        await server.releaseFirst()
        await second.value
        #expect(await server.patches == ["20:05", "20:10"])
    }

    // Break: a read still on its way lands after you flip a switch and puts the switch back, so the review you just
    // turned off looks on again (/code-review).
    @Test func aSlowReadDoesNotUndoASwitchYouFlipped() async throws {
        let server = HeldSecondGet(me: Self.me)
        let settings = NotificationSettingsStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
        await settings.load()
        let reload = Task { await settings.load() }
        while await !server.secondGetStarted { await Task.yield() }
        await settings.change(.reviewOn(false)).value
        await server.releaseGet()
        await reload.value
        guard case .loaded(let chosen) = settings.state else {
            Issue.record("expected your choices, got \(settings.state)")
            return
        }
        #expect(!chosen.reviewOn)
    }

    // Break: a page that couldn't load shows the defaults, which look like your choices.
    @Test func aFailedReadSaysSo() async {
        let settings = store(StubTransport(status: .internalServerError, json: "{}"))
        await settings.load()
        #expect(settings.state == .failed)
    }
}

/// Answers GET /v1/me with `me`, and holds the first PATCH until released; records each PATCH's `reviewAt` as it
/// arrives. No network.
private actor HeldFirstPatch: ClientTransport {
    private let me: String
    private(set) var patches: [String] = []
    private var release: CheckedContinuation<Void, Never>?
    private var released = false

    init(me: String) { self.me = me }

    func releaseFirst() {
        released = true
        release?.resume()
        release = nil
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if request.method == .patch, let body {
            let json = try JSONSerialization.jsonObject(
                with: Data(try await String(collecting: body, upTo: 10_000).utf8))
            let sent = (json as? [String: [String: Any]])?["notifications"]?["reviewAt"] as? String
            patches.append(sent ?? "?")
            if patches.count == 1 && !released { await withCheckedContinuation { release = $0 } }
        }
        var response = HTTPResponse(status: .ok)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(me))
    }
}

/// Answers every request with `me`, but holds the second GET until released (a slow read). No network.
private actor HeldSecondGet: ClientTransport {
    private let me: String
    private var gets = 0
    private var release: CheckedContinuation<Void, Never>?
    private var released = false
    var secondGetStarted: Bool { gets >= 2 }

    init(me: String) { self.me = me }

    func releaseGet() {
        released = true
        release?.resume()
        release = nil
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if request.method == .get {
            gets += 1
            if gets == 2 && !released { await withCheckedContinuation { release = $0 } }
        }
        var response = HTTPResponse(status: .ok)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(me))
    }
}
