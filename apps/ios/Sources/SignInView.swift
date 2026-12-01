import SwiftUI

/// Phase 1's only screen before sign-in. Sign in with Apple is wired up in task 14.
/// System styling only: NudgeUI comes with the first feature that draws a screen.
struct SignInView: View {
    let config: AppConfig?

    var body: some View {
        VStack(spacing: 16) {
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Nudge")
                .font(.largeTitle.bold())
            if config == nil {
                Text("This build isn't set up yet: its server and sign-in addresses are missing.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
    }
}
