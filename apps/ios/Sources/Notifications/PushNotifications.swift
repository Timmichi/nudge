import Observation
import UIKit
import UserNotifications
import os

/// Notifications on this phone (specs/012-reminders, decision 7 and "Smaller rules"; plan.md "Notifications"): iOS's
/// question right after the first save that leads to a notification, this phone's address for pings, and what a tapped
/// notification opens. One for the app, made by `AppDelegate` before launch ends, so a tap that launched Nudge isn't
/// missed.
@MainActor @Observable final class PushNotifications: NSObject {
    /// Where a tapped notification takes you: its `open`.
    enum Open: String, Equatable {
        /// A reminder's ping: Today with the tray open.
        case tray
        /// The 8 PM evening review: Today on tomorrow.
        case tomorrow
        /// Who is due today, and the flame's two: Today.
        case today
        /// The check-in warning, no longer sent: the check-in, for one still on your lock screen.
        case checkIn = "check_in"
        /// Not from a notification: the "Nudge Notification Settings" link in iOS Settings opens Settings ›
        /// Notifications (spec 10).
        case notificationSettings = "notification_settings"
    }

    /// Whether iOS lets Nudge notify: nil until read or before iOS has asked; false when they were turned off.
    private(set) var allowed: Bool?
    /// This phone's address for pings, from iOS once allowed; sent to the server with each open.
    private(set) var token: String?
    /// Counts iOS's answers with the address, one per open: each is sent, even when the address is the same.
    private(set) var registrations = 0
    /// A tapped notification still to be acted on; HomeView acts and clears it.
    var opened: Open?

    private let center = UNUserNotificationCenter.current()
    private static let log = Logger(subsystem: "so.trynudge.app", category: "push")

    /// The APNs this build's address belongs to, as its signing says: a build from Xcode (any scheme) is signed for
    /// the sandbox; TestFlight and the App Store carry no profile and use production.
    static let environment: String = {
        #if targetEnvironment(simulator)
            return "sandbox"
        #else
            let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            return environment(profile: url.flatMap { try? Data(contentsOf: $0) })
        #endif
    }()

    /// From the app's signing profile: its `aps-environment` ("development" is the sandbox); no profile is the App
    /// Store's (and TestFlight's) production.
    nonisolated static func environment(profile: Data?) -> String {
        guard let profile else { return "production" }
        // The profile is a signed plist: the plist sits in it as plain text.
        let text = String(decoding: profile, as: UTF8.self)
        guard let start = text.range(of: "<?xml"), let end = text.range(of: "</plist>"),
            let plist = try? PropertyListSerialization.propertyList(
                from: Data(text[start.lowerBound..<end.upperBound].utf8), format: nil) as? [String: Any],
            let entitlements = plist["Entitlements"] as? [String: Any],
            let aps = entitlements["aps-environment"] as? String
        else { return "production" }
        return aps == "development" ? "sandbox" : "production"
    }

    override init() {
        super.init()
        center.delegate = self
    }

    /// What Nudge asks iOS for. `providesAppNotificationSettings` puts a link to Settings › Notifications in iOS
    /// Settings (spec 10).
    private static let asked: UNAuthorizationOptions = [.alert, .sound, .badge, .providesAppNotificationSettings]

    /// A UI test's own answer (`--notifications-on`, `--notifications-off`), whatever iOS was told: iOS isn't asked.
    /// nil in any other run.
    private static var testAnswer: Bool? {
        #if DEBUG
            if CommandLine.arguments.contains("--notifications-on") { return true }
            if CommandLine.arguments.contains("--notifications-off") { return false }
        #endif
        return nil
    }

    /// Reads whether iOS allows notifications, and asks iOS for this phone's address when it does. Each open.
    func refresh() async {
        if let answer = Self.testAnswer {
            allowed = answer
            return
        }
        let settings = await center.notificationSettings()
        allowed = Self.allows(settings.authorizationStatus)
        guard allowed == true else { return }
        UIApplication.shared.registerForRemoteNotifications()
        // Allowed before the link to Settings › Notifications was asked for: asking again adds it, without a question.
        if !settings.providesAppNotificationSettings { await request() }
    }

    /// Right after a save that leads to a notification: iOS asks once; after that this only reads the answer.
    func askAfterSave() async {
        if Self.testAnswer == nil, await center.notificationSettings().authorizationStatus == .notDetermined {
            await request()
        }
        await refresh()
    }

    private func request() async {
        do {
            _ = try await center.requestAuthorization(options: Self.asked)
        } catch {
            Self.log.error("Asking for notifications failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Signed out: this phone's address is given up, so iOS shows none of the old account's pings, and Apple's 410 for
    /// the next one deletes the server's row. The next sign-in asks iOS for an address again (`refresh`).
    func signedOut() {
        UIApplication.shared.unregisterForRemoteNotifications()
        token = nil
    }

    /// "Turn on": iOS Settings, at Nudge's notifications.
    func openSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func registered(_ deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
        registrations += 1
    }

    func failedToRegister(_ error: any Error) {
        Self.log.error("No address for pings: \(String(describing: error), privacy: .public)")
    }

    /// nil before iOS has asked; true for allowed (provisional and for a while included); false when turned off.
    nonisolated static func allows(_ status: UNAuthorizationStatus) -> Bool? {
        switch status {
        case .notDetermined: nil
        case .denied: false
        case .authorized, .provisional, .ephemeral: true
        @unknown default: true
        }
    }

    /// The `open` a notification carries; an unknown or missing one opens Today.
    nonisolated static func open(_ userInfo: [AnyHashable: Any]) -> Open {
        (userInfo["open"] as? String).flatMap(Open.init(rawValue:)) ?? .today
    }
}

extension PushNotifications: UNUserNotificationCenterDelegate {
    /// With Nudge open, a ping still shows as a banner: the tray may be closed.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// The completion-handler form, called back on the main thread: UIKit stops the app when the async form's hidden
    /// completion handler runs off it (seen tapping a banner in the simulator).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let open = Self.open(response.notification.request.content.userInfo)
        Task { @MainActor in
            opened = open
            completionHandler()
        }
    }

    /// The "Nudge Notification Settings" link in iOS Settings.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?
    ) {
        Task { @MainActor in opened = .notificationSettings }
    }
}

/// Saving this phone's address for pings (POST /v1/devices), so the server sends this account's pings here.
enum DeviceCalls {
    static func save(_ api: Client, token: String, environment: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.saveDevice(
                body: .json(.init(token: token, environment: environment == "production" ? .production : .sandbox)))
            {
            case .noContent: return .saved(Saving.Saved())
            case .badRequest: return .refused("bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

/// Hands iOS's answers about this phone's address to `PushNotifications`, made at launch so a tap that opened Nudge
/// reaches it.
@MainActor final class AppDelegate: NSObject, UIApplicationDelegate {
    let push = PushNotifications()

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        push.registered(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        push.failedToRegister(error)
    }
}
