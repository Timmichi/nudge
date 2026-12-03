import AuthenticationServices
import SwiftUI

/// Phase 1's only screen before sign-in.
/// System styling only: NudgeUI comes with the first feature that draws a screen.
struct SignInView: View {
    let session: SessionStore?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 16) {
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Nudge")
                .font(.largeTitle.bold())
            if let session {
                SignInWithAppleButton(.signIn) { request in
                    session.prepare(request)
                } onCompletion: { result in
                    Task { await session.complete(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 50)
                .disabled(session.isSigningIn)
                if let message = session.errorMessage {
                    Text(message)
                        .foregroundStyle(.red)
                }
                #if DEBUG
                    // Xcode builds only: signs in without Apple (spec section 9, "Test sign-in").
                    Button("Test sign-in") {
                        Task { await session.signInAsTestUser() }
                    }
                    .disabled(session.isSigningIn)
                    // CI searches built apps for this identifier to prove TestFlight builds don't have the button.
                    .accessibilityIdentifier(SessionStore.testSignInButtonID)
                #endif
            } else {
                Text("This build isn't set up yet: its server and sign-in addresses are missing.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
    }
}
