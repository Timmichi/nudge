import Foundation
import Testing

@testable import Nudge

/// What each build sends to Sentry (plan.md, "Sentry and uptime"): the values come from Info.plist, and an
/// empty DSN (Debug, tests) keeps Sentry off.
struct ErrorReportingConfigTests {
    let staging: [String: Any] = [
        "NudgeSentryDSN": "https://key@o1.ingest.us.sentry.io/2",
        "NudgeSentryEnvironment": "staging",
        "NudgeRelease": "0f68c3e",
        "CFBundleVersion": "42.1",
    ]

    @Test func readsTheDSNEnvironmentReleaseAndBuildNumber() throws {
        let config = try #require(ErrorReportingConfig(info: staging))
        #expect(config.dsn == "https://key@o1.ingest.us.sentry.io/2")
        #expect(config.environment == "staging")
        #expect(config.release == "0f68c3e")
        #expect(config.dist == "42.1")
    }

    @Test(arguments: [nil, ""] as [String?])
    func staysOffWithoutADSN(dsn: String?) {
        var info = staging
        info["NudgeSentryDSN"] = dsn
        #expect(ErrorReportingConfig(info: info) == nil)
    }

    @Test func callsAnUnstampedBuildUnknown() throws {
        var info = staging
        info["NudgeRelease"] = ""
        info["NudgeSentryEnvironment"] = nil
        let config = try #require(ErrorReportingConfig(info: info))
        #expect(config.release == "unknown")
        #expect(config.environment == "unknown")
    }

    /// The Debug build (the app these tests run in) has the button and sends nothing: its DSN is empty
    /// (Config/Debug.xcconfig).
    @Test func theDebugBuildHasTheButtonAndSentryOff() {
        #expect(ErrorReporting.hasTestErrorButton)
        #expect(ErrorReportingConfig.current == nil)
    }
}
