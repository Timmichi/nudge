import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Answers every request with a fixed JSON body and remembers what it was sent. No network.
final class StubTransport: ClientTransport, @unchecked Sendable {
    let status: HTTPResponse.Status
    let json: String
    private(set) var requests: [HTTPRequest] = []

    init(status: HTTPResponse.Status = .ok, json: String) {
        self.status = status
        self.json = json
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        requests.append(request)
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

struct APIClientTests {
    let config = AppConfig(info: [
        "NudgeAPIBaseURL": "https://api.example.com",
        "NudgeSupabaseURL": "https://abcd.supabase.co",
        "NudgeSupabasePublishableKey": "sb_publishable_example",
    ])!

    @Test func decodesHealthThroughTheGeneratedClient() async throws {
        let transport = StubTransport(json: #"{"status":"ok","commit":"0123abc"}"#)
        let client = APIClient.make(config: config, transport: transport, accessToken: { nil })
        let body = try await client.getHealth().ok.body.json
        #expect(body.status == .ok)
        #expect(body.commit == "0123abc")
        #expect(transport.requests.first?.path == "/health")
    }

    @Test func sendsTheSessionTokenWhenSignedIn() async throws {
        let transport = StubTransport(json: #"{"id":"8f3c2a1e"}"#)
        let client = APIClient.make(config: config, transport: transport, accessToken: { "token-123" })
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
}
