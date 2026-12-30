import AuthenticationServices
import NudgeUI
import SwiftUI

/// The first setup as a new person gets it, with a way out for someone who already has an account.
struct FirstSetup: View {
    let session: SessionStore?
    /// Your friend is saved; the last screen is left.
    let onSaved: () -> Void
    /// On to Today; true when Nudge should tell you on the day it's back, which iOS has to allow.
    let onEnd: (_ asksToNotify: Bool) -> Void
    @State private var flow = StoryFlow()
    @State private var hasAccount = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if hasAccount {
                SetupHasAccount(session: session, onBack: { hasAccount = false }, onEnd: { onEnd(false) })
            } else {
                StoryView(flow: flow, session: session, onAccount: { hasAccount = true }, onEnd: onEnd)
            }
        }
        .transition(.opacity)
        .animation(NudgeMotion.page(reduceMotion: reduceMotion), value: hasAccount)
        .onChange(of: flow.isSaved) { _, saved in if saved { onSaved() } }
    }
}

/// "I already have an account": sign in, and straight to Today.
struct SetupHasAccount: View {
    let session: SessionStore?
    let onBack: () -> Void
    let onEnd: () -> Void

    var body: some View {
        ZStack {
            StoryBackdrop(.home)
            StoryStage { NudgeFilm(.idle, height: 260).standing(at: StoryArrival.nudge) }.ignoresSafeArea()
            StoryPage(
                title: "Welcome back", line: session?.errorMessage ?? "Sign in to see your friends.",
                // No way back while Apple's answer is on its way.
                back: session?.isSigningIn == true ? nil : onBack
            ) {
            } foot: {
                StorySignInButtons(session: session)
            }
        }
        .onChange(of: session?.state, initial: true) { _, state in
            if case .signedIn = state { onEnd() }
        }
    }
}

/// Sign in with Apple, and in Xcode builds a way to sign in without it, for the simulator and UI tests.
struct StorySignInButtons: View {
    let session: SessionStore?

    var body: some View {
        AppleSignInButton(session: session)
        #if DEBUG
            if let session {
                StoryQuietButton("Test sign-in") { Task { await session.signInAsTestUser() } }
            }
        #endif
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
