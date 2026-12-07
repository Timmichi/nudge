#if NUDGE_TEST_ERROR_BUTTON
    import NudgeUI
    import SwiftUI

    /// Debug and Staging builds only (NUDGE_TEST_ERROR_BUTTON, never Production): a Settings group that proves Sentry
    /// receives this build's errors. It lives in Settings so it never covers the app's own screens.
    struct SendTestErrorGroup: View {
        @State private var result: String?

        var body: some View {
            SettingsGroup("Staging") {
                SettingsRow("Send test error", subtitle: result ?? "Checks that Sentry gets this build's errors.") {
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
                // ios-archive.sh searches the Staging build for this identifier (it must be there) and the Production
                // build (it must never be).
                .accessibilityIdentifier("send-test-error-button")
            }
        }
    }
#endif
