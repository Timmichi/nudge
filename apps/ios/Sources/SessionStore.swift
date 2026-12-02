import Auth
import AuthenticationServices
import CryptoKit
import Foundation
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
    /// True from tapping the button until Supabase answers, so a second tap can't start a second sign-in.
    private(set) var isSigningIn = false

    let auth: AuthClient
    /// The random value behind the Apple request in flight. Apple only sees its SHA-256, and Supabase
    /// checks that the token Apple returns carries that hash, so a stolen token can't be replayed.
    private var nonce: String?
    private let defaults: UserDefaults
    private let log = Logger(subsystem: "so.trynudge.app", category: "sign-in")

    init(
        config: AppConfig,
        localStorage: any AuthLocalStorage = KeychainLocalStorage(),
        defaults: UserDefaults = .standard,
        fetch: @escaping AuthClient.FetchHandler = { try await URLSession.shared.data(for: $0) }
    ) {
        self.defaults = defaults
        auth = AuthClient(
            url: config.supabaseURL.appending(path: "auth/v1"),
            headers: ["apikey": config.supabasePublishableKey],
            localStorage: localStorage,
            fetch: fetch,
            // Show the saved session at launch even when it's expired. The SDK refreshes it right after
            // and keeps retrying while offline; a refresh Supabase refuses signs out.
            emitLocalSessionAsInitialSession: true
        )
    }

    /// Follows sign-in, refresh and sign-out for as long as the app runs.
    func watch() async {
        await forgetSessionFromAnEarlierInstall()
        for await (_, session) in auth.authStateChanges {
            state = session.map { .signedIn(userID: $0.user.id) } ?? .signedOut
        }
    }

    /// iOS keeps the Keychain after an app is deleted, so a reinstall would open signed in as before.
    /// The first launch after installing signs out that leftover session: deleting the app signs you out.
    private func forgetSessionFromAnEarlierInstall() async {
        let key = "so.trynudge.app.launchedBefore"
        guard !defaults.bool(forKey: key) else { return }
        do {
            try await auth.signOut(scope: .local)
        } catch {
            // The SDK removes the session from this phone before telling Supabase, so only that call failed.
            log.error("Couldn't tell Supabase about the sign-out: \(String(describing: error), privacy: .public)")
        }
        // Only now, so an app stopped halfway through clears the leftover session again next launch.
        defaults.set(true, forKey: key)
    }

    /// Called as Apple's sheet opens. No name or email is asked for: phase 1 stores nothing about the user.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        self.nonce = nonce
        request.requestedScopes = []
        request.nonce = Self.sha256(nonce)
    }

    /// Called when Apple's sheet closes.
    func complete(_ result: Result<ASAuthorization, any Error>) async {
        errorMessage = nil
        isSigningIn = true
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
