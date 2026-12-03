#if NUDGE_TEST_ERROR_BUTTON
    import SwiftUI

    /// Debug and Staging builds only (NUDGE_TEST_ERROR_BUTTON, never Production): proves Sentry receives this
    /// build's errors. System styling only, like the rest of phase 1.
    struct SendTestErrorButton: View {
        @State private var result: String?

        var body: some View {
            VStack(spacing: 4) {
                Button("Send test error") {
                    result = "Sending…"
                    Task {
                        if let id = await ErrorReporting.sendTestError() {
                            // Queued: Sentry sends it now, or later if the phone is offline.
                            result = "Queued for Sentry: \(id)"
                        } else {
                            result = "Sentry is off in this build."
                        }
                    }
                }
                // CI searches the Production build for this identifier and fails if it's there (ci.yml, ios job).
                .accessibilityIdentifier("send-test-error-button")
                if let result {
                    Text(result)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(.bottom)
        }
    }
#endif
