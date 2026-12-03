import Foundation
import Sentry

/// Where this build sends crashes and errors: Sentry project nudge-ios, per configuration (Config/*.xcconfig,
/// through Info.plist). Nil when the DSN is empty (Xcode runs), so Sentry stays off.
struct ErrorReportingConfig: Equatable {
    let dsn: String
    let environment: String
    /// The commit SHA the build was made from ("unknown" for a local build).
    let release: String
    /// The build number, so two builds of the same commit can be told apart.
    let dist: String?

    init?(info: [String: Any]) {
        guard let dsn = info["NudgeSentryDSN"] as? String, !dsn.isEmpty else { return nil }
        self.dsn = dsn
        environment = Self.nonEmpty(info["NudgeSentryEnvironment"]) ?? "unknown"
        release = Self.nonEmpty(info["NudgeRelease"]) ?? "unknown"
        dist = Self.nonEmpty(info["CFBundleVersion"])
    }

    static var current: ErrorReportingConfig? { ErrorReportingConfig(info: Bundle.main.infoDictionary ?? [:]) }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }
}

enum ErrorReporting {
    /// Whether this build has the "Send test error" button (Debug and Staging; never Production).
    static var hasTestErrorButton: Bool {
        #if NUDGE_TEST_ERROR_BUTTON
            true
        #else
            false
        #endif
    }

    /// Starts Sentry if this build has a DSN. Crashes and unhandled errors are then reported automatically.
    static func start(_ config: ErrorReportingConfig?) {
        guard let config else { return }
        SentrySDK.start { options in
            options.dsn = config.dsn
            options.environment = config.environment
            options.releaseName = config.release
            options.dist = config.dist
            options.sendDefaultPii = false  // no IP address or user details
            options.tracesSampleRate = 0  // errors only; no performance tracing
        }
    }
}

#if NUDGE_TEST_ERROR_BUTTON
    /// The error the "Send test error" button sends, so Sentry is proven to receive this build's errors.
    struct StagedTestError: LocalizedError {
        var errorDescription: String? { "Staged test error from the Send test error button" }
    }

    extension ErrorReporting {
        /// Sends a staged test error and waits briefly so it leaves the phone. Nil when Sentry is off in this build.
        static func sendTestError() -> String? {
            guard SentrySDK.isEnabled else { return nil }
            let id = SentrySDK.capture(error: StagedTestError())
            SentrySDK.flush(timeout: 5)
            return id.sentryIdString
        }
    }
#endif
