import Foundation
import Testing

@testable import Nudge

/// plan.md, "Settings/delete-account" and "API": the code from confirming with Apple goes with DELETE /v1/me; only a 204
/// counts as deleted; a refused code asks Apple again; a code from another Apple ID says so; anything else, a 401
/// included, stays and says try again.
struct AccountDeletionTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func delete(_ transport: StubTransport, code: String? = "apple-code") async -> AccountDeletion.Outcome {
        await AccountDeletion.delete(
            using: APIClient.make(config: config, transport: transport, accessToken: { realToken }), appleCode: code)
    }

    // Break: calling the wrong route or method, or dropping Apple's code, leaves the user stuck on the sheet.
    @Test func sendsApplesCodeAndIsDeletedOn204() async throws {
        let transport = StubTransport(status: .noContent, json: "")
        #expect(await delete(transport) == .deleted)
        #expect(transport.requests.first?.method == .delete)
        #expect(transport.requests.first?.path == "/v1/me")
        let sent = try #require(transport.bodies.first.flatMap { $0.data(using: .utf8) })
        #expect(try JSONDecoder().decode([String: String].self, from: sent) == ["appleAuthorizationCode": "apple-code"])
    }

    // Break: treating a refused code as a plain failure tells the user to retry with a code that can never work.
    @Test func asksAppleAgainWhenTheCodeIsRefused() async {
        let transport = StubTransport(status: .badRequest, json: #"{"error":"apple_code_refused"}"#)
        #expect(await delete(transport) == .appleRefused)
    }

    // Break: hiding not_you behind "try again" leaves someone confirming with the wrong Apple ID forever.
    @Test func saysItsADifferentAppleIDOn403() async {
        #expect(await delete(StubTransport(status: .forbidden, json: #"{"error":"not_you"}"#)) == .notYou)
    }

    // Break: signing out on a 401 would tell the user it's gone when nothing was deleted.
    @Test func notDeletedOn401() async {
        #expect(await delete(StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)) == .failed)
    }

    // Break: treating 503 as done leaves the Supabase sign-in behind with no way to finish it.
    @Test func notDeletedOn503() async {
        #expect(await delete(StubTransport(status: .serviceUnavailable, json: #"{"error":"try_again"}"#)) == .failed)
    }

    // Break: signing out when offline would leave the account and everything in it on the server.
    @Test func notDeletedWhenTheCallFails() async {
        let api = APIClient.make(config: config, transport: FailingTransport(), accessToken: { realToken })
        #expect(await AccountDeletion.delete(using: api, appleCode: "c") == .failed)
    }
}
