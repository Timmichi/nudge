import AuthenticationServices
import NudgeUI
import SwiftUI

/// Step 7: Sign in with Apple, then everything picked so far is saved.
struct SetupSignIn: View {
    let flow: SetupFlow
    /// Nil in the -setup sample, which has no server.
    let session: SessionStore?
    /// On to Today without what couldn't be saved.
    let onSkip: () -> Void

    private var signedIn: Bool {
        if case .signedIn = session?.state { true } else { false }
    }

    var body: some View {
        Group {
            if !signedIn {
                SetupPage(
                    title: "Sign in to save \(flow.name)",
                    line: session?.errorMessage
                        ?? "It keeps \(flow.name) and everything you add safe if you change phones.",
                    apple: AppleSignInButton(session: session), quiet: .testSignIn(session), back: { flow.back() }
                ) { SetupAlien() }
            } else if case .failed(let parts) = flow.saving?.state {
                SetupNotSaved(name: flow.name, parts: parts, retry: save, skip: onSkip)
            } else {
                SetupPage(title: "Saving \(flow.name)", line: "This takes a moment.") {
                    VStack(spacing: NudgeSpace.xl) {
                        SetupAlien()
                        ProgressView()
                    }
                }
            }
        }
        .onChange(of: signedIn, initial: true) { if signedIn { save() } else { flow.signedOut() } }
    }

    private func save() {
        guard let session else { return }
        Task { await flow.save(to: session.api) }
    }
}

/// Something didn't save. Try again carries on from there, and nobody has to stay.
struct SetupNotSaved: View {
    let name: String
    let parts: [SetupSaving.Part]
    let retry: () -> Void
    let skip: () -> Void

    var body: some View {
        SetupPage(
            title: "Couldn’t save \(what)", line: "Check your connection, then try again.",
            main: SetupChoice(title: "Try again", action: retry),
            quiet: SetupChoice(title: "Go to Today without it", action: skip)
        ) { SetupAlien() }
    }

    /// The first part that isn't saved: the others wait for it.
    private var what: String {
        switch parts.first {
        case .news: "what’s new with \(name)"
        case .did: "what you did"
        case .missed: "someone you miss"
        case .friend, nil: name
        }
    }
}

/// Apple's own button, for the setup and for signing in later.
struct AppleSignInButton: View {
    let session: SessionStore?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SignInWithAppleButton(.signIn) { request in
            session?.prepare(request)
        } onCompletion: { result in
            Task { await session?.complete(result) }
        }
        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
        .frame(height: 50)
        .clipShape(.capsule)
        .disabled(session?.isSigningIn == true)
    }
}

extension SetupChoice {
    /// Xcode builds only: signs in without Apple, for the simulator and UI tests.
    @MainActor static func testSignIn(_ session: SessionStore?) -> SetupChoice? {
        #if DEBUG
            guard let session else { return nil }
            return SetupChoice(title: "Test sign-in") { Task { await session.signInAsTestUser() } }
        #else
            return nil
        #endif
    }
}
