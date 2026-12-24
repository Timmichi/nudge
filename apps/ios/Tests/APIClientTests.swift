import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// GET and PUT /v1/me's answer: you, with the notification settings at their defaults (specs/012-reminders).
func meJSON(id: String, timeZone: String) -> String {
    #"{"id":"\#(id)","timeZone":"\#(timeZone)","agentConsent":false,"#
        + #""notifications":{"reviewOn":true,"reviewAt":"20:00","stillOpenOn":true,"stillOpenAt":"18:00","#
        + #""checkInWarningOn":true}}"#
}

/// Answers every request with a fixed JSON body and remembers what it was sent. No network.
final class StubTransport: ClientTransport, @unchecked Sendable {
    let status: HTTPResponse.Status
    let json: String
    private(set) var requests: [HTTPRequest] = []
    /// The body of each request, as text.
    private(set) var bodies: [String] = []
    /// A whole screen sends several requests at once.
    private let lock = NSLock()

    init(status: HTTPResponse.Status = .ok, json: String) {
        self.status = status
        self.json = json
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        lock.withLock { requests.append(request) }
        // Room for the chat's longest message: 2,000 characters and 10 turns of 2,000.
        if let body {
            let text = try await String(collecting: body, upTo: 100_000)
            lock.withLock { bodies.append(text) }
        }
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

let realToken = SessionToken(value: "token-123", isTestUser: false)
let testUserToken = SessionToken(value: "test-token-456", isTestUser: true)

func appConfig(apiBaseURL: String) -> AppConfig {
    AppConfig(info: [
        "NudgeAPIBaseURL": apiBaseURL,
        "NudgeSupabaseURL": "https://abcd.supabase.co",
        "NudgeSupabasePublishableKey": "sb_publishable_example",
    ])!
}

struct APIClientTests {
    let config = appConfig(apiBaseURL: "https://api.example.com")

    @Test func decodesHealthThroughTheGeneratedClient() async throws {
        let transport = StubTransport(json: #"{"status":"ok","commit":"0123abc"}"#)
        let client = APIClient.make(config: config, transport: transport, accessToken: { nil })
        let body = try await client.getHealth().ok.body.json
        #expect(body.status == .ok)
        #expect(body.commit == "0123abc")
        #expect(transport.requests.first?.path == "/health")
    }

    @Test func sendsTheSessionTokenWhenSignedIn() async throws {
        let transport = StubTransport(json: meJSON(id: "8f3c2a1e", timeZone: "Europe/Paris"))
        let client = APIClient.make(config: config, transport: transport, accessToken: { realToken })
        let me = try await client.getMe().ok.body.json
        #expect(me.id == "8f3c2a1e")
        #expect(transport.requests.first?.headerFields[.authorization] == "Bearer token-123")
    }

    @Test func sendsNoTokenWhenSignedOut() async throws {
        let transport = StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)
        let client = APIClient.make(config: config, transport: transport, accessToken: { nil })
        let output = try await client.getMe()
        #expect(transport.requests.first?.headerFields[.authorization] == nil)
        guard case .unauthorized = output else {
            Issue.record("expected 401, got \(output)")
            return
        }
    }

    // Plan, "Over plain http, only a test user's token is sent": anyone on the same Wi-Fi can read plain http.

    /// The Authorization header the API receives for /v1/me from a client at `apiBaseURL` holding `token`.
    func authorizationSent(apiBaseURL: String, token: SessionToken) async throws -> String? {
        let transport = StubTransport(json: meJSON(id: "8f3c2a1e", timeZone: "Europe/Paris"))
        let client = APIClient.make(
            config: appConfig(apiBaseURL: apiBaseURL), transport: transport, accessToken: { token })
        _ = try await client.getMe()
        return transport.requests.first?.headerFields[.authorization]
    }

    @Test func neverSendsARealSessionsTokenOverPlainHTTP() async throws {
        let sent = try await authorizationSent(apiBaseURL: "http://macbook.local:3000", token: realToken)
        #expect(sent == nil)
    }

    @Test func sendsATestUsersTokenOverPlainHTTP() async throws {
        let sent = try await authorizationSent(apiBaseURL: "http://macbook.local:3000", token: testUserToken)
        #expect(sent == "Bearer test-token-456")
    }

    @Test func sendsARealSessionsTokenOverHTTPS() async throws {
        let sent = try await authorizationSent(apiBaseURL: "https://api.example.com", token: realToken)
        #expect(sent == "Bearer token-123")
    }
}
