import Foundation
import HTTPTypes
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Settings › Privacy (spec 010, "Fixed words", Consent sheet; Tim, 2026-12-21): the "Let Nudge use AI" switch reads
/// Allow from GET /v1/me. Off saves Not now at once, with no confirm; on asks with the consent sheet first, and only
/// Allow turns it on.
@MainActor struct AIConsentSettingsTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private static func me(allowed: Bool, search: Bool = false) -> String {
        #"{"id":"u1","timeZone":"America/New_York","agentConsent":\#(allowed),"searchConsent":\#(search),"#
            + #""notifications":{"reviewOn":true,"reviewAt":"20:00","stillOpenOn":true,"stillOpenAt":"18:00","checkInWarningOn":true}}"#
    }

    private func store(_ transport: some ClientTransport) -> AIConsentStore {
        AIConsentStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    /// GET /v1/me with your Allow, then the consent route's 204.
    private static func server(allowed: Bool) -> ScriptedTransport {
        ScriptedTransport([(.ok, me(allowed: allowed)), (.noContent, "")])
    }

    /// The last body sent.
    private static func sent(_ transport: ScriptedTransport) -> [String: Any]? {
        guard let body = transport.bodies.last?.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    }

    /// `allow` in the last body sent.
    private static func sentAllow(_ transport: ScriptedTransport) -> Bool? { sent(transport)?["allow"] as? Bool }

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

    // "3 for these, the first to name Voyage AI": the server sends notes there only for an Allow on 3. Break: the new
    // words sent under the old number, so notes are never found by meaning; or 3 sent for words that leave Voyage AI out.
    @Test func allowSendsTheNumberOfTheWordsNamingVoyage() async {
        let transport = Self.server(allowed: false)
        let consent = store(transport)
        await consent.load()
        await consent.turn(on: true)
        await consent.allow()
        #expect(Self.sent(transport)?["version"] as? Int == 3)
        #expect(AgentConsentSheet.message.contains("Voyage AI"))
    }

    // Break: Settings says your notes go to Voyage AI while your Allow is on words that didn't name it, or leaves it out
    // once you allow the new ones.
    @Test func namesVoyageOnceYourAllowCoversIt() async {
        let transport = ScriptedTransport([
            (.ok, Self.me(allowed: true)), (.noContent, ""), (.noContent, ""),
        ])
        let consent = store(transport)
        await consent.load()
        #expect(consent.subtitle == "Your words, notes and plans go to Anthropic (Claude)")
        await consent.turn(on: false)
        await consent.turn(on: true)
        await consent.allow()
        #expect(consent.subtitle.contains("also go to Voyage AI"))

        let covered = store(StubTransport(json: Self.me(allowed: true, search: true)))
        await covered.load()
        #expect(covered.subtitle.contains("also go to Voyage AI"))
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

    // Break: Allow tapped in the chat, then Settings opened offline still says "Nothing goes to Anthropic or Voyage AI"
    // from the read before it (from /code-review).
    @Test func aReadThatFailsLaterNeverSaysNothingGoes() async {
        let consent = store(ScriptedTransport([(.ok, Self.me(allowed: false)), (.internalServerError, "")]))
        await consent.load()
        #expect(consent.note?.hasPrefix("Nothing goes to Anthropic or Voyage AI.") == true)
        await consent.load()
        #expect(consent.loadFailed)
        #expect(consent.allowed == nil)
        #expect(consent.note == nil)
    }

    // Break: the switch turned on just before a read fails, and after Allow the page still says it couldn't check.
    @Test func allowClearsAFailedRead() async {
        let consent = store(
            ScriptedTransport([(.ok, Self.me(allowed: false)), (.internalServerError, ""), (.noContent, "")]))
        await consent.load()
        await consent.turn(on: true)
        await consent.load()
        await consent.allow()
        #expect(consent.allowed == true)
        #expect(!consent.loadFailed)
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
