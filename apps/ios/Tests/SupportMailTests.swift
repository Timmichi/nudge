import Foundation
import Testing

@testable import Nudge

/// The mails the app fills in for you (spec 010, item 10): to support@trynudge.so, with your words and the app's
/// version.
struct SupportMailTests {
    /// Break: the version missing, so a report can't be matched to a build, or your words changed on the way.
    @Test func feedbackHasYourWordsAndTheVersion() {
        let mail = SupportMail.feedback("The calendar is confusing", version: "Nudge 1.0 (87)")
        #expect(mail.subject == "Feedback about Nudge")
        #expect(mail.body == "The calendar is confusing\n\nNudge 1.0 (87)")
    }

    /// Without Apple's Mail, the mailto: link carries every word, even past an "&" or a "#". Break: the body cut at
    /// the first "&", or the link not made at all.
    @Test func theMailtoLinkKeepsEveryWord() throws {
        let mail = SupportMail.feedback("Dates & times #2 = confusing?", version: "Nudge 1.0 (87)")
        let link = try #require(mail.link)
        let parts = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false))
        #expect(parts.path == "support@trynudge.so")
        #expect(
            parts.queryItems?.first { $0.name == "body" }?.value == "Dates & times #2 = confusing?\n\nNudge 1.0 (87)")
        #expect(parts.queryItems?.first { $0.name == "subject" }?.value == "Feedback about Nudge")
    }
}
