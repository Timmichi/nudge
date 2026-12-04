import Foundation
import Testing

@testable import Nudge

/// plan.md, "Settings/delete-account": only a 204 from DELETE /v1/me counts as deleted; anything else, a 401
/// included, stays and says try again.
struct AccountDeletionTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func delete(_ transport: StubTransport) async -> Bool {
        await AccountDeletion.delete(
            using: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    // Break: calling the wrong route or method, or not treating 204 as done, leaves the user stuck on the sheet.
    @Test func deletedOn204() async {
        let transport = StubTransport(status: .noContent, json: "")
        #expect(await delete(transport))
        #expect(transport.requests.first?.method == .delete)
        #expect(transport.requests.first?.path == "/v1/me")
    }

    // Break: signing out on a 401 would tell the user it's gone when nothing was deleted.
    @Test func notDeletedOn401() async {
        #expect(await !delete(StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)))
    }

    // Break: treating 503 as done leaves the Supabase sign-in behind with no way to finish it.
    @Test func notDeletedOn503() async {
        #expect(await !delete(StubTransport(status: .serviceUnavailable, json: #"{"error":"try_again"}"#)))
    }

    // Break: signing out when offline would leave the account and everything in it on the server.
    @Test func notDeletedWhenTheCallFails() async {
        let api = APIClient.make(config: config, transport: FailingTransport(), accessToken: { realToken })
        #expect(await !AccountDeletion.delete(using: api))
    }
}
