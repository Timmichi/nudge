import NudgeUI
import SwiftUI

/// The first setup as a new person gets it, with a way out for someone who already has an account.
struct FirstSetup: View {
    let session: SessionStore?
    /// Your friend is saved; a few screens are left. Both say whether what's saved leads to a notification.
    let onSaved: (_ asksToNotify: Bool) -> Void
    /// On to Today.
    let onEnd: (_ asksToNotify: Bool) -> Void
    @State private var flow = SetupFlow()
    @State private var hasAccount = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if hasAccount {
                SetupHasAccount(session: session, onBack: { hasAccount = false }, onEnd: { onEnd(false) })
            } else {
                SetupView(flow: flow, session: session, onAccount: signIn) {
                    onEnd(flow.leadsToNotifications)
                }
            }
        }
        .transition(.opacity)
        .animation(NudgeMotion.page(reduceMotion: reduceMotion), value: hasAccount)
        .onChange(of: flow.isSaved) { _, saved in if saved { onSaved(flow.leadsToNotifications) } }
        // One sky under both while they change.
        .nudgeSky()
    }

    private func signIn() {
        hasAccount = true
    }
}

/// "I already have an account": sign in, and straight to Today.
struct SetupHasAccount: View {
    let session: SessionStore?
    let onBack: () -> Void
    let onEnd: () -> Void

    var body: some View {
        SetupPage(
            title: "Welcome back", line: session?.errorMessage ?? "Sign in to see your friends.",
            apple: AppleSignInButton(session: session), quiet: .testSignIn(session),
            // No way back while Apple's answer is on its way.
            back: session?.isSigningIn == true ? nil : onBack
        ) { SetupAlien() }
        .onChange(of: session?.state, initial: true) { _, state in
            if case .signedIn = state { onEnd() }
        }
    }
}
