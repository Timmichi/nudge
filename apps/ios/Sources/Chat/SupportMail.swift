import Foundation

/// A mail to Nudge's support address, filled in for you to send from iOS's mail sheet in the app (spec 010, item 10
/// and decision 8). Nudge has no email service of its own: you tap Send.
struct SupportMail: Equatable, Identifiable {
    static let address = "support@trynudge.so"

    let subject: String
    let body: String
    var id: String { subject + "\n" + body }

    /// Feedback about the app, from Nudge's feedback card: your words, then the app's version.
    static func feedback(_ words: String, version: String = appVersion) -> SupportMail {
        SupportMail(subject: "Feedback about Nudge", body: "\(words)\n\n\(version)")
    }

    /// Report on something Nudge's AI wrote (spec 010, decision 8): its words and the id the server logged it by.
    static func report(_ words: String, id: String, version: String = appVersion) -> SupportMail {
        SupportMail(
            subject: "Report: something Nudge wrote",
            body: "What Nudge wrote:\n\(words)\n\nIts id: \(id)\n\(version)\n\nWhat was wrong with it (optional):\n")
    }

    /// "Nudge 1.0 (87)": the version and build, so a mail says which build it came from.
    static var appVersion: String { version(Bundle.main.infoDictionary ?? [:]) }

    static func version(_ info: [String: Any]) -> String {
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Nudge \(short) (\(build))"
    }

    /// The same mail as a mailto: link, for a phone without Apple's Mail set up (another mail app may take it).
    var link: URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        guard let subject = subject.addingPercentEncoding(withAllowedCharacters: allowed),
            let body = body.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        return URL(string: "mailto:\(Self.address)?subject=\(subject)&body=\(body)")
    }
}
