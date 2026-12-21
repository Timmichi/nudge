import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Settings › Privacy (spec 010, "Fixed words", Consent sheet; Tim, 2026-12-21): the "Let Nudge use AI" switch reads
/// Allow from GET /v1/me. Off saves Not now at once, with no confirm; on asks with the consent sheet first, and only
/// Allow turns it on.
@MainActor struct AIConsentSettingsTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private static func me(allowed: Bool) -> String {
        #"{"id":"u1","timeZone":"America/New_York","agentConsent":\#(allowed),"notifications":{"reviewOn":true,"#
            + #""reviewAt":"20:00","stillOpenOn":true,"stillOpenAt":"18:00","checkInWarningOn":true}}"#
    }

    private func store(_ transport: some ClientTransport) -> AIConsentStore {
        AIConsentStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    /// GET /v1/me with your Allow, then the consent route's 204.
    private static func server(allowed: Bool) -> ScriptedTransport {
        ScriptedTransport([(.ok, me(allowed: allowed)), (.noContent, "")])
    }

    /// `allow` in the last body sent.
    private static func sentAllow(_ transport: ScriptedTransport) -> Bool? {
        guard let body = transport.bodies.last?.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else { return nil }
        return json["allow"] as? Bool
    }

    // Break: the switch shows on for someone who never tapped Allow (or off for someone who did), or reads another route.
    @Test(arguments: [true, false]) func showsYourAllowFromMe(_ allowed: Bool) async {
        let transport = StubTransport(json: Self.me(allowed: allowed))
        let consent = store(transport)
        await consent.load()
        #expect(consent.allowed == allowed)
        #expect(transport.requests.map(\.path) == ["/v1/me"])
    }

    // Break: off asks "Are you sure?" first, or only changes on screen, so Nudge keeps sending your words to Anthropic.
    @Test func offSavesNotNowAtOnce() async {
        let transport = Self.server(allowed: true)
        let consent = store(transport)
        await consent.load()
        await consent.turn(on: false)
        #expect(consent.allowed == false)
        #expect(!consent.sheetShown)
        #expect(transport.requests.last?.path == "/v1/agent/consent")
        #expect(Self.sentAllow(transport) == false)
    }

    // Break: on saves Allow without showing the words, so someone allows what they never read; or Allow on the sheet
    // doesn't reach the server.
    @Test func onShowsTheSheetAndOnlyAllowTurnsItOn() async {
        let transport = Self.server(allowed: false)
        let consent = store(transport)
        await consent.load()
        await consent.turn(on: true)
        #expect(consent.sheetShown)
        #expect(consent.allowed == false)
        #expect(transport.requests.map(\.path) == ["/v1/me"])
        await consent.allow()
        #expect(consent.allowed == true)
        #expect(!consent.sheetShown)
        #expect(Self.sentAllow(transport) == true)
    }

    // Break: Not now on the sheet turns the switch on anyway, or sends something.
    @Test func notNowLeavesItOff() async {
        let transport = StubTransport(json: Self.me(allowed: false))
        let consent = store(transport)
        await consent.load()
        await consent.turn(on: true)
        consent.notNow()
        #expect(!consent.sheetShown)
        #expect(consent.allowed == false)
        #expect(transport.requests.map(\.path) == ["/v1/me"])
    }

    // Break: Settings opened offline shows no Privacy group and no way to get it back (from /code-review); or a retry
    // that works still says it couldn't load.
    @Test func aReadThatFailedSaysSoAndCanBeTriedAgain() async {
        let consent = store(ScriptedTransport([(.internalServerError, ""), (.ok, Self.me(allowed: true))]))
        await consent.load()
        #expect(consent.loadFailed)
        #expect(consent.allowed == nil)
        await consent.load()
        #expect(!consent.loadFailed)
        #expect(consent.allowed == true)
    }

    // Break: an off that didn't save (offline, or refused) shows off, so you think nothing goes to Anthropic when it
    // still does.
    @Test(arguments: [(HTTPResponse.Status.notFound, #"{"error":"not_found"}"#), (.internalServerError, "")])
    func anOffThatDidntSaveGoesBack(_ answer: (HTTPResponse.Status, String)) async {
        let consent = store(ScriptedTransport([(.ok, Self.me(allowed: true)), answer]))
        await consent.load()
        await consent.turn(on: false)
        #expect(consent.allowed == true)
        #expect(consent.saveFailed)
    }
}
