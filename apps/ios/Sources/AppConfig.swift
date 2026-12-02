import Foundation

/// Where this build talks to, read from Info.plist (set per configuration in Config/*.xcconfig).
struct AppConfig: Equatable {
    let apiBaseURL: URL
    let supabaseURL: URL
    let supabasePublishableKey: String

    /// Nil when any value is missing or isn't a valid http(s) URL, so the app can say it isn't set up.
    init?(info: [String: Any]) {
        guard
            let api = Self.url(info["NudgeAPIBaseURL"]),
            let supabase = Self.url(info["NudgeSupabaseURL"]),
            let key = info["NudgeSupabasePublishableKey"] as? String, !key.isEmpty
        else { return nil }
        apiBaseURL = api
        supabaseURL = supabase
        supabasePublishableKey = key
    }

    static var current: AppConfig? { AppConfig(info: Bundle.main.infoDictionary ?? [:]) }

    private static func url(_ value: Any?) -> URL? {
        guard let text = value as? String, let url = URL(string: text),
              let scheme = url.scheme, ["http", "https"].contains(scheme), url.host() != nil
        else { return nil }
        return url
    }
}
