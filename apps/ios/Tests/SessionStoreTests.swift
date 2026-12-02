import AuthenticationServices
import Auth
import Foundation
import Synchronization
import Testing
@testable import Nudge

/// Keeps the session in memory instead of the Keychain.
final class MemoryStorage: AuthLocalStorage {
    private let items = Mutex<[String: Data]>([:])
    func store(key: String, value: Data) throws { items.withLock { $0[key] = value } }
    func retrieve(key: String) throws -> Data? { items.withLock { $0[key] } }
    func remove(key: String) throws { _ = items.withLock { $0.removeValue(forKey: key) } }
}

/// Stands in for Supabase: answers every request with a fixed session and remembers what it was sent.
final class FakeSupabase: Sendable {
    static let userID = UUID(uuidString: "f33d3ec9-a2ee-47c4-80e1-5bd919f3d8b8")!
    private let sent = Mutex<[URLRequest]>([])
    var requests: [URLRequest] { sent.withLock { $0 } }

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        sent.withLock { $0.append(request) }
        let now = Date().timeIntervalSince1970
        let body = """
        {"access_token":"access-123","token_type":"bearer","expires_in":3600,"expires_at":\(Int(now) + 3600),
         "refresh_token":"refresh-123","user":{"id":"\(Self.userID.uuidString.lowercased())","aud":"authenticated",
         "app_metadata":{"provider":"apple"},"user_metadata":{},
         "created_at":"2026-12-02T10:00:00Z","updated_at":"2026-12-02T10:00:00Z"}}
        """
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

@MainActor
struct SessionStoreTests {
    let config = AppConfig(info: [
        "NudgeAPIBaseURL": "https://api.example.com",
        "NudgeSupabaseURL": "https://abcd.supabase.co",
        "NudgeSupabasePublishableKey": "sb_publishable_example",
    ])!

    @Test func hashesTheNonceWithSHA256() {
        #expect(SessionStore.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func makesANewRandomNonceEachTime() {
        let first = SessionStore.randomNonce()
        #expect(first.count == 64)
        #expect(first != SessionStore.randomNonce())
    }

    @Test func signsInWithApplesTokenAndShowsTheUser() async throws {
        let supabase = FakeSupabase()
        let store = SessionStore(config: config, localStorage: MemoryStorage(), fetch: supabase.fetch)
        let watching = Task { await store.watch() }
        defer { watching.cancel() }
        try await waitFor { store.state == .signedOut }

        let request = ASAuthorizationAppleIDProvider().createRequest()
        store.prepare(request)
        #expect(request.requestedScopes == [])
        try await store.signIn(appleIDToken: "apple-id-token")
        try await waitFor { store.state == .signedIn(userID: FakeSupabase.userID) }

        // Supabase gets the raw nonce; Apple got only its hash.
        let sent = try #require(supabase.requests.first)
        #expect(sent.url?.absoluteString == "https://abcd.supabase.co/auth/v1/token?grant_type=id_token")
        #expect(sent.value(forHTTPHeaderField: "apikey") == "sb_publishable_example")
        let body = try #require(JSONSerialization.jsonObject(with: sent.httpBody ?? Data()) as? [String: Any])
        #expect(body["provider"] as? String == "apple")
        #expect(body["id_token"] as? String == "apple-id-token")
        let nonce = try #require(body["nonce"] as? String)
        #expect(request.nonce == SessionStore.sha256(nonce))
    }

    @Test func refusesToSignInWithoutANonce() async {
        let supabase = FakeSupabase()
        let store = SessionStore(config: config, localStorage: MemoryStorage(), fetch: supabase.fetch)
        await #expect(throws: SessionStore.SignInError.noNonce) {
            try await store.signIn(appleIDToken: "apple-id-token")
        }
        #expect(supabase.requests.isEmpty)
    }

    /// Waits up to 2 seconds for the SDK's event to reach the store.
    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }
}
