import Auth
import AuthenticationServices
import CryptoKit
import Foundation
import NudgeUI
import Observation
import os

/// Who is signed in. Supabase's Auth SDK keeps the session in the Keychain and refreshes it;
/// this only turns its events into what the screens show.
@MainActor @Observable
final class SessionStore {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(userID: UUID)
    }

    private(set) var state: State = .loading
    /// Shown under the button when the last sign-in failed. Nil after a cancel.
    private(set) var errorMessage: String?
    /// True from opening Apple's sheet until Supabase answers, so a second tap can't start a second sign-in
    /// (and replace the nonce the first one needs).
    private(set) var isSigningIn = false

    let auth: AuthClient
    /// Our API, called with this session's access token (the SDK refreshes it before it expires).
    let api: Client
    /// What the pages last read, for opening with no connection. It goes whenever the sign-in ends.
    private let copy: SavedCopy
    /// When the copy a tab opens with was saved.
    func copySaved(_ tab: TabBar.Tab) -> Date? { copy.saved(tab) }
    /// The random value behind the Apple request in flight. Apple only sees its SHA-256, and Supabase
    /// checks that the token Apple returns carries that hash, so a stolen token can't be replayed.
    private var nonce: String?
    private let defaults: UserDefaults
    private let forgetSavedSession: () throws -> Void
    /// False in builds that talk to the deployed servers, which always refuse test users (plan.md, test sign-in).
    private let keepsTestSessions: Bool
    private let log = Logger(subsystem: "so.trynudge.app", category: "sign-in")

    /// The Keychain service the session is kept under. Nothing else of Nudge's is stored there.
    nonisolated static let keychainService = "so.trynudge.app.session"

    init(
        config: AppConfig,
        localStorage: any AuthLocalStorage = KeychainLocalStorage(service: SessionStore.keychainService),
        defaults: UserDefaults = .standard,
        forgetSavedSession: @escaping () throws -> Void = SessionStore.deleteKeychainSession,
        keepsTestSessions: Bool = SessionStore.buildKeepsTestSessions,
        copy: SavedCopy = SavedCopy(),
        fetch: @escaping AuthClient.FetchHandler = { try await URLSession.shared.data(for: $0) }
    ) {
        self.defaults = defaults
        self.forgetSavedSession = forgetSavedSession
        self.keepsTestSessions = keepsTestSessions
        self.copy = copy
        let auth = AuthClient(
            url: config.supabaseURL.appending(path: "auth/v1"),
            headers: ["apikey": config.supabasePublishableKey],
            localStorage: localStorage,
            fetch: fetch,
            // Show the saved session at launch even when it's expired. The SDK refreshes it right after
            // and keeps retrying while offline; a refresh Supabase refuses signs out.
            emitLocalSessionAsInitialSession: true
        )
        self.auth = auth
        api = APIClient.make(config: config, copy: copy) {
            do {
                let session = try await auth.session
                return SessionToken(value: session.accessToken, isTestUser: session.user.isAnonymous)
            } catch AuthError.sessionMissing {
                // Signed out: the call goes without a token and the API answers 401.
                return nil
            }
            // Any other error (offline, or the refresh failed) fails the call itself, so the page says it
            // couldn't reach the server rather than that the sign-in was refused.
        }
    }

    /// Follows sign-in, refresh and sign-out for as long as the app runs.
    func watch() async {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains(Self.resetSessionArgument) {
                // Treated like a fresh install, so the cleanup below deletes any saved session.
                defaults.removeObject(forKey: Self.launchedBeforeKey)
            }
        #endif
        forgetSessionFromAnEarlierInstall()
        for await (event, session) in auth.authStateChanges {
            // A sign-in on this install overwrites any leftover session, so there's nothing left to clear.
            if event == .signedIn { defaults.set(true, forKey: Self.launchedBeforeKey) }
            if let session, session.user.isAnonymous, !keepsTestSessions {
                // A test sign-in saved by an Xcode build of the same app (the Keychain is shared): this build's
                // server refuses it, so every call would fail. Back to sign-in.
                await forgetTestSession()
                continue
            }
            // At launch no session can also mean the Keychain couldn't be read yet, so only a sign-out removes them.
            if let session { copy.open(for: session.user.id) } else if event != .initialSession { copy.forget() }
            state = session.map { .signedIn(userID: $0.user.id) } ?? .signedOut
        }
    }

    /// Only builds run from Xcode (Debug) keep a test user's session.
    nonisolated static var buildKeepsTestSessions: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// Signs out the saved session only if it is still a test user's. An event can be stale (a second one queued
    /// behind the first), and a real sign-in made meanwhile must stay.
    func forgetTestSession() async {
        guard let saved = auth.currentSession, saved.user.isAnonymous else {
            if auth.currentSession == nil { state = .signedOut }
            return
        }
        state = .signedOut
        do {
            try await auth.signOut(scope: .local)
        } catch {
            log.error("Couldn't remove a test session: \(String(describing: error), privacy: .public)")
        }
    }

    /// iOS keeps the Keychain after an app is deleted, so a reinstall would open signed in as before.
    /// The first launch after installing deletes that leftover session: deleting the app signs you out.
    /// It runs before the SDK first reads the session. The launch is marked done only once the delete
    /// is confirmed, so a failed or interrupted delete is tried again next launch.
    private func forgetSessionFromAnEarlierInstall() {
        guard !defaults.bool(forKey: Self.launchedBeforeKey) else { return }
        do {
            try forgetSavedSession()
            defaults.set(true, forKey: Self.launchedBeforeKey)
        } catch {
            log.error(
                "Couldn't clear a session left by an earlier install: \(String(describing: error), privacy: .public)")
        }
    }

    private static let launchedBeforeKey = "so.trynudge.app.launchedBefore"

    /// Deletes the saved session from the Keychain. Finding nothing to delete counts as done.
    nonisolated static func deleteKeychainSession() throws {
        let query = [kSecClass: kSecClassGenericPassword, kSecAttrService: keychainService] as CFDictionary
        let status = SecItemDelete(query)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    /// Called as Apple's sheet opens. No name or email is asked for: phase 1 stores nothing about the user.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        self.nonce = nonce
        isSigningIn = true
        request.requestedScopes = []
        request.nonce = Self.sha256(nonce)
    }

    /// Called when Apple's sheet closes.
    func complete(_ result: Result<ASAuthorization, any Error>) async {
        errorMessage = nil
        defer { isSigningIn = false }
        do {
            let credential = try result.get().credential as? ASAuthorizationAppleIDCredential
            guard let data = credential?.identityToken, let idToken = String(data: data, encoding: .utf8) else {
                throw SignInError.noIdentityToken
            }
            try await signIn(appleIDToken: idToken)
        } catch let error as ASAuthorizationError where error.code == .canceled {
            log.info("Sign in with Apple cancelled")
        } catch {
            log.error("Sign in failed: \(String(describing: error), privacy: .public)")
            errorMessage = "Couldn't sign in. Try again."
        }
    }

    /// Trades Apple's token for a Supabase session. `watch()` then sees the sign-in and shows the empty page.
    func signIn(appleIDToken: String) async throws {
        guard let nonce else { throw SignInError.noNonce }
        self.nonce = nil
        try await auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(provider: .apple, idToken: appleIDToken, nonce: nonce)
        )
    }

    enum SignInError: Error {
        case noIdentityToken
        case noNonce
    }

    /// 32 random bytes as hex.
    static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "The system random generator failed")
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

#if DEBUG
    extension SessionStore {
        /// The button's identifier, which UI tests tap and CI searches built apps for. Long enough that an
        /// optimised build stores it as plain text.
        static let testSignInButtonID = "test-sign-in-button"

        /// A launch argument for UI tests: start signed out, whatever an earlier run left in the Keychain.
        static let resetSessionArgument = "--reset-session"

        /// Builds run from Xcode only (spec section 9, "Test sign-in"): Supabase makes a throwaway staging user
        /// with no name or email, so the simulator and UI tests can sign in without Apple. Staging and
        /// Production builds don't contain this, and our API refuses these users unless ALLOW_TEST_SIGN_IN=true
        /// and APP_ENV=local.
        func signInAsTestUser() async {
            guard !isSigningIn else { return }  // a quick second tap mustn't make a second test user
            errorMessage = nil
            isSigningIn = true
            defer { isSigningIn = false }
            do {
                _ = try await auth.signInAnonymously()
            } catch {
                log.error("Test sign-in failed: \(String(describing: error), privacy: .public)")
                errorMessage = "Couldn't sign in. Try again."
            }
        }
    }
#endif

extension SessionStore {
    /// A test user (Mac only) signs in anonymously and has no Apple ID, so deleting skips confirming with Apple.
    var isTestUser: Bool { auth.currentSession?.user.isAnonymous ?? false }

    /// Back to the sign-in screen, on this phone only (Settings, and after deleting the account). watch() sees the
    /// sign-out. The SDK forgets the saved session before it tells Supabase, so this works offline too.
    func signOut() async {
        do {
            // This device only: the SDK's default (.global) would also sign the account out on other phones.
            try await auth.signOut(scope: .local)
        } catch {
            log.error("Sign-out failed: \(String(describing: error), privacy: .public)")
        }
    }
}

#if NUDGE_TEST_ERROR_BUTTON
    extension SessionStore {
        /// Staging and Debug builds only: your own access token, for the chat inspector on your Mac
        /// (apps/api/evals/inspector), refreshed first so a paste lasts the full hour. The refresh is the SDK's own,
        /// shared with its auto-refresh (one at a time per refresh token), so the phone stays signed in; one Supabase
        /// refuses means the session had already ended, and the row says to try again.
        func accessTokenForInspector() async throws -> (value: String, expiresAt: Date) {
            let fresh = try await auth.refreshSession()
            return (fresh.accessToken, Date(timeIntervalSince1970: fresh.expiresAt))
        }
    }
#endif
