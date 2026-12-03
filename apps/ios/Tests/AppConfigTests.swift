import Foundation
import Testing

@testable import Nudge

struct AppConfigTests {
    let complete: [String: Any] = [
        "NudgeAPIBaseURL": "https://api.example.com",
        "NudgeSupabaseURL": "https://abcd.supabase.co",
        "NudgeSupabasePublishableKey": "sb_publishable_example",
    ]

    @Test func readsAllThreeValues() throws {
        let config = try #require(AppConfig(info: complete))
        #expect(config.apiBaseURL == URL(string: "https://api.example.com"))
        #expect(config.supabaseURL == URL(string: "https://abcd.supabase.co"))
        #expect(config.supabasePublishableKey == "sb_publishable_example")
    }

    @Test(arguments: ["NudgeAPIBaseURL", "NudgeSupabaseURL", "NudgeSupabasePublishableKey"])
    func isMissingWhenAValueIsEmpty(key: String) {
        var info = complete
        info[key] = ""
        #expect(AppConfig(info: info) == nil)
    }

    @Test func rejectsAnAddressThatIsNotHttp() {
        var info = complete
        info["NudgeAPIBaseURL"] = "localhost:3000"
        #expect(AppConfig(info: info) == nil)
    }
}
