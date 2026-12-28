import Foundation
import HTTPTypes
import Testing
import UserNotifications

@testable import Nudge

/// Notifications on the phone (specs/012-reminders, decision 7 and "Smaller rules"): what a tapped notification opens,
/// and when the tray says "Notifications are off".
struct PushNotificationsTests {
    // The server's `open` (plan.md, S6 and S7): "tray" for a ping, "tomorrow" for the evening review, "today" for
    // who is due and the flame's two, "check_in" for a check-in warning from before; one this build doesn't
    // know opens Today. Break: "check_in" read as its Swift name and sent to Today, or a ping's tap not opening the tray.
    @Test func aTappedNotificationOpensWhatItSays() {
        #expect(PushNotifications.open(["open": "tray"]) == .tray)
        #expect(PushNotifications.open(["open": "tomorrow"]) == .tomorrow)
        #expect(PushNotifications.open(["open": "check_in"]) == .checkIn)
        #expect(PushNotifications.open(["open": "friends"]) == .today)
        #expect(PushNotifications.open([:]) == .today)
    }

    // Spec 10: "iOS Settings links to this page." Break: the "Nudge Notification Settings" link in iOS Settings opens
    // Today, or nothing, instead of Settings › Notifications.
    @MainActor @Test func iOSSettingsLinkOpensNotificationSettings() async {
        let push = PushNotifications()
        push.userNotificationCenter(.current(), openSettingsFor: nil)
        // iOS may call from any thread, so the link reaches the page on the main actor, a moment later.
        for _ in 0..<10 where push.opened == nil { await Task.yield() }
        #expect(push.opened == .notificationSettings)
    }

    // Decision 7: "Notifications are off · Turn on" shows only when they were turned off, never before iOS has asked
    // (the question comes after the first save that pings). Break: the line showing on a new phone that was never asked.
    @Test func offOnlyAfterTheyWereTurnedOff() {
        #expect(PushNotifications.allows(.notDetermined) == nil)
        #expect(PushNotifications.allows(.denied) == false)
        #expect(PushNotifications.allows(.authorized) == true)
        #expect(PushNotifications.allows(.provisional) == true)
    }

    // The address belongs to the APNs the build is signed for: any build from Xcode (the Staging and Production schemes
    // included) has a development profile and a sandbox address; TestFlight and the App Store have no profile.
    // Break: a Release build run from Xcode sending "production", so Apple refuses every ping (/code-review).
    @Test func theEnvironmentComesFromTheSigningProfile() {
        func profile(_ aps: String) -> Data {
            // A real profile wraps its plist in signature bytes.
            Data([0x30, 0x82, 0xff, 0x00])
                + Data(
                    """
                    <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>\
                    <key>aps-environment</key><string>\(aps)</string></dict></dict></plist>
                    """.utf8) + Data([0xa0, 0x00, 0xff])
        }
        #expect(PushNotifications.environment(profile: profile("development")) == "sandbox")
        #expect(PushNotifications.environment(profile: profile("production")) == "production")
        #expect(PushNotifications.environment(profile: nil) == "production")
    }

    // plan.md S6: POST /v1/devices `{ token, environment }`, 204. A build from Xcode says "sandbox", so the server
    // sends its pings by APNs's sandbox. Break: the address sent with the wrong field names or environment, so no
    // ping ever reaches this phone.
    @Test func thisPhonesAddressIsSentWithItsEnvironment() async throws {
        let transport = RecordingTransport([(.noContent, "")])
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport, accessToken: { realToken })
        let answer = await DeviceCalls.save(api, token: "a1b2", environment: PushNotifications.environment)
        guard case .saved = answer else {
            Issue.record("Not saved: \(answer)")
            return
        }
        let body = try transport.body(0)
        #expect(body["token"] as? String == "a1b2")
        #expect(body["environment"] as? String == "sandbox")
    }
}
