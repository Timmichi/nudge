import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// What happens for each answer PUT /v1/me can give (apps/api/openapi.json: 200 {id, timeZone}, 400, 401), and that the
/// phone's time zone is what's sent (spec F1, flow 1: "your account is made on that first sign-in, with your phone's
/// time zone").
struct AccountSyncTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func send(_ transport: StubTransport, timeZone: String = "Europe/Paris") async -> AccountSync.Result {
        await AccountSync.send(
            timeZone: timeZone, to: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    // Break: sending a fixed or empty zone, or GET instead of PUT, would save the wrong day boundaries.
    @Test func sendsThePhonesTimeZoneWithPut() async throws {
        let transport = StubTransport(json: #"{"id":"8f3c2a1e","timeZone":"Asia/Tokyo"}"#)
        #expect(await send(transport, timeZone: "Asia/Tokyo") == .ready)
        #expect(transport.requests.first?.method == .put)
        #expect(transport.requests.first?.path == "/v1/me")
        let sent = try #require(transport.bodies.first.flatMap { $0.data(using: .utf8) })
        #expect(try JSONDecoder().decode([String: String].self, from: sent) == ["timeZone": "Asia/Tokyo"])
    }

    // Break: treating a refused sign-in as "couldn't reach" hides why it failed.
    @Test func saysTheServerRefusedTheSignInOn401() async {
        #expect(await send(StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)) == .unauthorized)
    }

    // Break: showing Today after the server refused the time zone would leave the account unmade.
    @Test func failsOnABadTimeZone() async {
        #expect(await send(StubTransport(status: .badRequest, json: #"{"error":"bad_time_zone"}"#)) == .failed)
    }

    // Break: showing Today while offline, before the account exists.
    @Test func failsWhenTheCallFails() async {
        let api = APIClient.make(config: config, transport: FailingTransport(), accessToken: { realToken })
        #expect(await AccountSync.send(timeZone: "Europe/Paris", to: api) == .failed)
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
