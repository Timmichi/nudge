import Auth
import AuthenticationServices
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
    var isEmpty: Bool { items.withLock { $0.isEmpty } }
    func removeAll() { items.withLock { $0.removeAll() } }
}

/// Stands in for Supabase: answers every request with a fixed session and remembers what it was sent.
final class FakeSupabase: Sendable {
    static let userID = UUID(uuidString: "f33d3ec9-a2ee-47c4-80e1-5bd919f3d8b8")!
    private let sent = Mutex<[URLRequest]>([])
    /// True: every session it hands out is a test user's (Supabase's anonymous sign-in).
    private let anonymous: Bool
    /// Holds the answer to the first request until `release()`, so a test decides when it arrives. Later requests
    /// are answered at once.
    private let firstAnswer = AsyncStream.makeStream(of: Never.self)
    private let holdsFirstAnswer: Bool

    init(anonymous: Bool = false, holdsFirstAnswer: Bool = false) {
        self.anonymous = anonymous
        self.holdsFirstAnswer = holdsFirstAnswer
    }
    var requests: [URLRequest] { sent.withLock { $0 } }

    /// Answers the held first request (or lets it through at once if it hasn't come yet).
    func release() { firstAnswer.continuation.finish() }

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let isFirst = sent.withLock {
            $0.append(request)
            return $0.count == 1
        }
        if holdsFirstAnswer, isFirst {
            for await _ in firstAnswer.stream {}
            try Task.checkCancellation()  // as URLSession does when the sign-in is called off
        }
        let now = Date().timeIntervalSince1970
        let body = """
            {"access_token":"access-123","token_type":"bearer","expires_in":3600,"expires_at":\(Int(now) + 3600),
             "refresh_token":"refresh-123","user":{"id":"\(Self.userID.uuidString.lowercased())","aud":"authenticated",
             "app_metadata":{"provider":"apple"},"user_metadata":{},"is_anonymous":\(anonymous),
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
        let store = makeStore(supabase)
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
        let store = makeStore(supabase)
        await #expect(throws: SessionStore.SignInError.noNonce) {
            try await store.signIn(appleIDToken: "apple-id-token")
        }
        #expect(supabase.requests.isEmpty)
    }

    @Test func staysSignedInAfterARelaunchButNotAfterAReinstall() async throws {
        let supabase = FakeSupabase()
        let keychain = MemoryStorage()
        let firstInstall = freshDefaults()

        let store = makeStore(supabase, keychain: keychain, defaults: firstInstall)
        try await signIn(store)

        let relaunched = makeStore(supabase, keychain: keychain, defaults: firstInstall)
        let watchingRelaunch = Task { await relaunched.watch() }
        defer { watchingRelaunch.cancel() }
        try await waitFor { relaunched.state == .signedIn(userID: FakeSupabase.userID) }

        // Deleting the app clears its settings but iOS keeps the Keychain.
        let reinstalled = makeStore(supabase, keychain: keychain, defaults: freshDefaults())
        let watchingReinstall = Task { await reinstalled.watch() }
        defer { watchingReinstall.cancel() }
        try await waitFor { reinstalled.state == .signedOut }
        #expect(keychain.isEmpty)
    }

    @Test func triesAgainNextLaunchWhenClearingTheOldSessionFails() async throws {
        let supabase = FakeSupabase()
        let keychain = MemoryStorage()
        try await signIn(makeStore(supabase, keychain: keychain))

        // Reinstalled, but the Keychain delete fails on the first launch.
        let reinstall = freshDefaults()
        let failing = SessionStore(
            config: config, localStorage: keychain, defaults: reinstall,
            forgetSavedSession: {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecInteractionNotAllowed))
            },
            fetch: supabase.fetch
        )
        let watchingFailing = Task { await failing.watch() }
        defer { watchingFailing.cancel() }
        try await waitFor { failing.state != .loading }
        // That launch is over before the next one starts, as when the app is quit. Left running, its client shared the
        // Keychain with the next one and could still be working when the test ended (CI, PR 499: the test run went
        // quiet right after this test and was restarted).
        watchingFailing.cancel()
        await watchingFailing.value

        // The next launch tries again and clears it.
        let next = makeStore(supabase, keychain: keychain, defaults: reinstall)
        let watchingNext = Task { await next.watch() }
        defer { watchingNext.cancel() }
        try await waitFor { next.state == .signedOut }
        #expect(keychain.isEmpty)
        watchingNext.cancel()
        await watchingNext.value
    }

    @Test func keepsASignInMadeAfterAFailedClear() async throws {
        let supabase = FakeSupabase()
        let keychain = MemoryStorage()
        let reinstall = freshDefaults()
        let failingClear = SessionStore(
            config: config, localStorage: keychain, defaults: reinstall,
            forgetSavedSession: {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecInteractionNotAllowed))
            },
            fetch: supabase.fetch
        )
        try await signIn(failingClear)

        // The sign-in replaced whatever was left, so the next launch must not clear it.
        let next = makeStore(supabase, keychain: keychain, defaults: reinstall)
        let watching = Task { await next.watch() }
        defer { watching.cancel() }
        try await waitFor { next.state == .signedIn(userID: FakeSupabase.userID) }
    }

    @Test func blocksASecondTapFromOpeningAppleUntilSupabaseAnswers() async {
        let store = makeStore(FakeSupabase())
        #expect(!store.isSigningIn)
        store.prepare(ASAuthorizationAppleIDProvider().createRequest())
        #expect(store.isSigningIn)
        await store.complete(.failure(ASAuthorizationError(.canceled)))
        #expect(!store.isSigningIn)
    }

    @Test func testSignInMakesAThrowawayUserWithoutApple() async throws {
        let supabase = FakeSupabase()
        let store = makeStore(supabase)
        let watching = Task { await store.watch() }
        defer { watching.cancel() }
        try await waitFor { store.state == .signedOut }

        await store.signInAsTestUser()
        try await waitFor { store.state == .signedIn(userID: FakeSupabase.userID) }

        // Supabase's anonymous sign-up, with the publishable key, and no email, phone or password.
        let sent = try #require(supabase.requests.first)
        #expect(sent.url?.absoluteString == "https://abcd.supabase.co/auth/v1/signup")
        #expect(sent.value(forHTTPHeaderField: "apikey") == "sb_publishable_example")
        let bodyData = try #require(sent.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        #expect(body["email"] == nil)
        #expect(body["phone"] == nil)
        #expect(body["password"] == nil)
        #expect(!store.isSigningIn)
    }

    // Break: dropping the isSigningIn check lets a second tap, made while Supabase is still answering the first,
    // make a second test user.
    // The limit only matters if a change breaks the sign-in: the test then fails instead of holding up the whole run.
    @Test(.timeLimit(.minutes(1))) func aSecondTapDoesNotMakeASecondTestUser() async {
        let supabase = FakeSupabase(holdsFirstAnswer: true)
        let store = makeStore(supabase)
        let firstTap = Task { await store.signInAsTestUser() }
        while supabase.requests.isEmpty, !Task.isCancelled { await Task.yield() }

        // The first sign-up is with Supabase and not yet answered: the second tap lands now, not some time later.
        await store.signInAsTestUser()
        supabase.release()
        await firstTap.value
        #expect(supabase.requests.count == 1)
    }

    // Spec 020, "Saving": signing out removes the copies, and so does a sign-in that ends by itself; the SDK says both
    // the same way. Break: friends' names and notes staying on the phone after sign-out, or none saved while signed in.
    @Test func copiesAreKeptWhileSignedInAndGoWithTheSignIn() async throws {
        let copy = SavedCopy.temporary()
        let store = makeStore(FakeSupabase(), copy: copy)
        let watching = Task { await store.watch() }
        defer { watching.cancel() }
        try await waitFor { store.state == .signedOut }
        store.prepare(ASAuthorizationAppleIDProvider().createRequest())
        try await store.signIn(appleIDToken: "apple-id-token")
        try await waitFor { store.state == .signedIn(userID: FakeSupabase.userID) }

        let api = APIClient.make(
            config: config, transport: StubTransport(json: #"{"groups":[]}"#), copy: copy, accessToken: { realToken })
        _ = try await api.listFriends().ok
        _ = try await SavedCopy.$reading.withValue(true) { try await api.listFriends().ok }

        await store.signOut()
        try await waitFor { store.state == .signedOut }
        copy.open(for: FakeSupabase.userID)
        await #expect(throws: (any Error).self) {
            try await SavedCopy.$reading.withValue(true) { try await api.listFriends().ok }
        }
    }

    @Test func aStagingBuildDropsATestSignInSavedByAnXcodeBuild() async throws {
        // Xcode's build and the Staging build are the same app to iOS, so they share the Keychain and settings.
        let supabase = FakeSupabase(anonymous: true)
        let keychain = MemoryStorage()
        let settings = freshDefaults()
        let xcodeBuild = makeStore(supabase, keychain: keychain, defaults: settings)
        let watchingXcode = Task { await xcodeBuild.watch() }
        try await waitFor { xcodeBuild.state == .signedOut }
        await xcodeBuild.signInAsTestUser()
        try await waitFor { xcodeBuild.state == .signedIn(userID: FakeSupabase.userID) }
        watchingXcode.cancel()

        let staging = makeStore(supabase, keychain: keychain, defaults: settings, keepsTestSessions: false)
        let watchingStaging = Task { await staging.watch() }
        defer { watchingStaging.cancel() }
        try await waitFor { staging.state == .signedOut && keychain.isEmpty }
    }

    @Test func aLateTestSessionCleanupLeavesARealSignInAlone() async throws {
        // A cleanup queued for an earlier test session runs after the user has signed in with Apple.
        let keychain = MemoryStorage()
        let settings = freshDefaults()
        try await signIn(makeStore(FakeSupabase(), keychain: keychain, defaults: settings))

        let staging = makeStore(FakeSupabase(), keychain: keychain, defaults: settings, keepsTestSessions: false)
        await staging.forgetTestSession()
        #expect(staging.auth.currentSession?.user.id == FakeSupabase.userID)
        #expect(!keychain.isEmpty)
    }

    @Test func aStagingBuildKeepsARealSignIn() async throws {
        let supabase = FakeSupabase()
        let keychain = MemoryStorage()
        let settings = freshDefaults()
        try await signIn(makeStore(supabase, keychain: keychain, defaults: settings))

        let staging = makeStore(supabase, keychain: keychain, defaults: settings, keepsTestSessions: false)
        let watching = Task { await staging.watch() }
        defer { watching.cancel() }
        try await waitFor { staging.state == .signedIn(userID: FakeSupabase.userID) }
    }

    private func makeStore(
        _ supabase: FakeSupabase, keychain: MemoryStorage = MemoryStorage(), defaults: UserDefaults? = nil,
        keepsTestSessions: Bool = true, copy: SavedCopy = .temporary()
    ) -> SessionStore {
        SessionStore(
            config: config, localStorage: keychain, defaults: defaults ?? freshDefaults(),
            forgetSavedSession: { keychain.removeAll() }, keepsTestSessions: keepsTestSessions, copy: copy,
            fetch: supabase.fetch
        )
    }

    /// Settings as on a newly installed app.
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "SessionStoreTests-\(UUID().uuidString)")!
    }

    private func signIn(_ store: SessionStore) async throws {
        let watching = Task { await store.watch() }
        defer { watching.cancel() }
        try await waitFor { store.state == .signedOut }
        store.prepare(ASAuthorizationAppleIDProvider().createRequest())
        try await store.signIn(appleIDToken: "apple-id-token")
        try await waitFor { store.state == .signedIn(userID: FakeSupabase.userID) }
    }

    /// Waits up to 2 seconds for the SDK's event to reach the store.
    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }
}
