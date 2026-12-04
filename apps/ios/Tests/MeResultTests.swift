import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// What the empty page shows for each answer PUT /v1/me can give (apps/api/openapi.json: 200 {id, timeZone}, 400, 401).
struct MeResultTests {
    let config = AppConfig(info: [
        "NudgeAPIBaseURL": "https://api.example.com",
        "NudgeSupabaseURL": "https://abcd.supabase.co",
        "NudgeSupabasePublishableKey": "sb_publishable_example",
    ])!

    private func load(_ transport: any ClientTransport) async -> MeResult {
        await MeResult.load(from: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    @Test func showsTheIdTheAPIAnswers() async {
        #expect(await load(StubTransport(json: #"{"id":"8f3c2a1e","timeZone":"Europe/Paris"}"#)) == .id("8f3c2a1e"))
    }

    /// Checks the call only: the stub doesn't record bodies. The integration tests check what the server stores.
    @Test func callsPutMe() async throws {
        let transport = StubTransport(json: #"{"id":"8f3c2a1e","timeZone":"Europe/Paris"}"#)
        _ = await load(transport)
        let request = try #require(transport.requests.first)
        #expect(request.method == .put)
        #expect(request.path == "/v1/me")
    }

    @Test func saysItCouldNotReachTheServerWhenTheTimeZoneIsRefused() async {
        #expect(await load(StubTransport(status: .badRequest, json: #"{"error":"bad_time_zone"}"#)) == .failed)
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
