import Foundation
import HTTPTypes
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

    // Break: a change the server refused stays on screen as if saved, so you think the 8 PM one is off when it isn't.
    @Test func aRefusedChangeSaysSoAndShowsWhatIsSaved() async {
        let server = ScriptedTransport([(.ok, Self.me), (.badRequest, #"{"error":"bad_request"}"#), (.ok, Self.me)])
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

    // Break: a page that couldn't load shows the defaults, which look like your choices.
    @Test func aFailedReadSaysSo() async {
        let settings = store(StubTransport(status: .internalServerError, json: "{}"))
        await settings.load()
        #expect(settings.state == .failed)
    }
}
