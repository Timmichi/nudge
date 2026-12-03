import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// What the empty page shows for each answer GET /v1/me can give (apps/api/openapi.json: 200 {id}, 401).
struct MeResultTests {
    let config = AppConfig(info: [
        "NudgeAPIBaseURL": "https://api.example.com",
        "NudgeSupabaseURL": "https://abcd.supabase.co",
        "NudgeSupabasePublishableKey": "sb_publishable_example",
    ])!

    private func load(_ transport: any ClientTransport) async -> MeResult {
        await MeResult.load(from: APIClient.make(config: config, transport: transport, accessToken: { "token-123" }))
    }

    @Test func showsTheIdTheAPIAnswers() async {
        #expect(await load(StubTransport(json: #"{"id":"8f3c2a1e"}"#)) == .id("8f3c2a1e"))
    }

    @Test func saysTheServerDoesNotAcceptTheSignInOn401() async {
        #expect(await load(StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)) == .unauthorized)
    }

    @Test func saysItCouldNotReachTheServerOnAnyOtherAnswer() async {
        #expect(await load(StubTransport(status: .internalServerError, json: #"{"error":"x"}"#)) == .failed)
    }

    @Test func saysItCouldNotReachTheServerWhenTheSessionCannotBeRefreshed() async {
        // Offline or a failed refresh must not look like a refused sign-in: the call fails, it isn't sent bare.
        let transport = StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)
        let api = APIClient.make(
            config: config, transport: transport, accessToken: { throw URLError(.notConnectedToInternet) })
        #expect(await MeResult.load(from: api) == .failed)
        #expect(transport.requests.isEmpty)
    }

    @Test func saysItCouldNotReachTheServerWhenTheCallFails() async {
        #expect(await load(FailingTransport()) == .failed)
    }
}

/// A transport whose every call fails, like the API being down or the phone offline.
struct FailingTransport: ClientTransport {
    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        throw URLError(.notConnectedToInternet)
    }
}
