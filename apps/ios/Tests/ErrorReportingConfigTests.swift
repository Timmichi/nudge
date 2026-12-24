import Foundation
import Sentry
import Testing

@testable import Nudge

/// What each build sends to Sentry (plan.md, "Sentry and uptime"): the values come from Info.plist, and an
/// empty DSN (Debug, tests) keeps Sentry off.
struct ErrorReportingConfigTests {
    // Break: words searched for in your notes leaving the phone in an error report.
    @Test func whatYouSearchForIsntReported() {
        let crumb = Breadcrumb(level: .info, category: "http")
        crumb.setData(value: "https://api.example.com/v1/notes/search", key: "url")
        crumb.setData(value: "q=knee", key: "http.query")
        let event = Event(level: .error)
        event.request = SentryRequest()
        event.request?.queryString = "q=knee"
        event.breadcrumbs = [crumb]
        let sent = ErrorReporting.withoutQuery(event)
        #expect(sent.request?.queryString == nil)
        #expect(sent.breadcrumbs?.first?.data?.keys.sorted() == ["url"])
    }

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

    /// Xcode runs (the Debug build these tests run in) send nothing: its DSN is empty (Config/Debug.xcconfig).
    @Test func theDebugBuildSendsNothing() {
        #expect(ErrorReportingConfig.current == nil)
    }
}
