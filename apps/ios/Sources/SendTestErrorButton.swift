#if NUDGE_TEST_ERROR_BUTTON
    import SwiftUI

    /// Debug and Staging builds only (NUDGE_TEST_ERROR_BUTTON, never Production): proves Sentry receives this
    /// build's errors. System styling only, like the rest of phase 1.
    struct SendTestErrorButton: View {
        @State private var result: String?

        var body: some View {
            VStack(spacing: 4) {
                Button("Send test error") {
                    if let id = ErrorReporting.sendTestError() {
                        result = "Sent to Sentry: \(id)"
                    } else {
                        result = "Sentry is off in this build."
                    }
                }
                // The TestFlight upload searches the Production build for this identifier (task 24).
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
