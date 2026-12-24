import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// VoiceOver finds only what shows.
@MainActor struct HiddenFromVoiceOverTests {
    private let question = "Who do you want to keep up with?"

    // Break: `accessibilityHidden(false)` around Today while it shows, which brings back the words hidden inside it.
    @Test func theOpenTrayHidesTheWordsBehindIt() async throws {
        try await VoiceOver.onScreen(home) { view in
            _ = try await VoiceOver.find(question, in: view)
            #expect(try await VoiceOver.find("Reminders, 0 left", in: view).accessibilityActivate())
            let close = try await VoiceOver.find("Close", in: view)
            #expect(await eventually { !VoiceOver.read(in: view).contains(question) }, "Read behind the open tray")
            #expect(close.accessibilityActivate())
            _ = try await VoiceOver.find(question, in: view)
        }
    }

    /// The whole home screen of someone with no friends yet: GET /v1/me and GET /v1/today in one answer.
    private var home: some View {
        let json =
            #"{"id":"u1","timeZone":"Europe/Paris","agentConsent":false,"#
            + #""notifications":{"reviewOn":true,"reviewAt":"20:00","stillOpenOn":true,"stillOpenAt":"18:00","#
            + #""checkInWarningOn":true},"hasFriends":false,"rerollsPaused":false,"#
            + #""days":[{"date":"2026-12-08","name":"Tue","bubbles":[],"friends":[],"done":0,"total":0}],"#
            + #""stars":{"total":0,"week":0},"#
            + #""streak":{"days":0,"state":"going","monthRing":false,"wentUp":null,"lost":null},"toSettle":null}"#
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
            accessToken: { realToken })
        return HomeView(api: api, account: "voice-over-test", isTestUser: false, signOut: {})
            .environment(PushNotifications())
    }
}
