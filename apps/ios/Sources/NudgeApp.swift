import NudgeUI
import SwiftUI

@main
struct NudgeApp: App {
    /// Nil when this build's addresses are missing; the sign-in screen then says so.
    /// Also nil while unit tests run inside the app, so they never reach staging or the Keychain.
    @State private var session: SessionStore?
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    /// Notifications: iOS hands this phone's address and tapped notifications to the app's delegate.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    #if DEBUG
        /// Launched with -gallery, -components or -today: show a gallery or sample screen only.
        private static var isGalleryLaunch: Bool {
            ["-gallery", "-components", "-today", "-tray", "-mark", "-settings", "-notes", "-story", "-setups"].contains
            {
                CommandLine.arguments.contains($0)
            }
        }
    #endif

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init() {
        #if DEBUG
            // The galleries only look at NudgeUI: no session, no Sentry (spec Q28).
            if Self.isGalleryLaunch {
                _session = State(initialValue: nil)
                return
            }
        #endif
        // Sentry starts before anything else is built, so a crash while setting up the session is reported too.
        // Never while unit tests run.
        if !Self.isRunningTests {
            ErrorReporting.start(.current)
        }
        _session = State(initialValue: Self.isRunningTests ? nil : AppConfig.current.map { SessionStore(config: $0) })
    }

    var body: some Scene {
        WindowGroup {
            content.onChange(of: appearance, initial: true) { appearance.apply() }
        }
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
            // Xcode builds only, never the session or Sentry (spec Q28):
            // -gallery: the tokens; -components: NudgeUI's parts (add -sheet to open the sample sheet);
            // -today: Today with sample bubbles (add -empty for the empty Today, -bubbles 3 for only the first 3, -promise
            // for the sample promise sheet over it, -welcome-back or -remember for those sheets, -reminder for the
            // sample reminder card);
            // -tray: the reminders tray's states on the sky; -mark: Nudge's mark, at rest and cooking;
            // -settings: Settings (add -sheet for the delete sheet);
            // -notes: Notes with made-up notes (add -empty, -many, -one-friend or -failing);
            // -notifications: Settings › Notifications (add -one-off or -blocked);
            // -story: the first setup, with no server (add -hopes to start after the talk).
            if CommandLine.arguments.contains("-gallery") {
                TokensGallery()
            } else if CommandLine.arguments.contains("-today") {
                SampleToday(empty: CommandLine.arguments.contains("-empty"))
                    .nudgeSheet(isPresented: .constant(CommandLine.arguments.contains("-promise"))) {
                        PromiseSheetSample()
                    }
                    .nudgeSheet(isPresented: .constant(CommandLine.arguments.contains("-welcome-back"))) {
                        WelcomeBackSample(remember: false)
                    }
                    .nudgeSheet(isPresented: .constant(CommandLine.arguments.contains("-remember"))) {
                        WelcomeBackSample(remember: true)
                    }
                    .nudgeSheet(isPresented: .constant(CommandLine.arguments.contains("-reminder"))) {
                        ReminderSheetSample()
                    }
            } else if CommandLine.arguments.contains("-notes") {
                SampleNotes()
            } else if CommandLine.arguments.contains("-mark") {
                NudgeMarkStates().frame(maxWidth: .infinity, maxHeight: .infinity).background(NudgeColor.softPage)
            } else if CommandLine.arguments.contains("-tray") {
                ReminderTrayStates().padding(.horizontal, NudgeChrome.side).frame(maxHeight: .infinity).nudgeSky()
            } else if CommandLine.arguments.contains("-settings") {
                SettingsView(
                    signOut: .init(
                        orFirst: { CommandLine.arguments.contains("-unsaved") ? .unsaved(2) : nil }, anyway: {}),
                    deleteAccount: { .failed }, showDeleteSheet: CommandLine.arguments.contains("-sheet")
                )
            } else if CommandLine.arguments.contains("-notifications") {
                NotificationsSample(
                    oneOff: CommandLine.arguments.contains("-one-off"),
                    blocked: CommandLine.arguments.contains("-blocked"))
            } else if CommandLine.arguments.contains("-tour") {
                TourView {}
            } else if CommandLine.arguments.contains("-story") {
                StorySample()
            } else if CommandLine.arguments.contains("-setups") {
                SetupTester()
            } else if CommandLine.arguments.contains("-components") {
                ComponentsGallery(showSheet: CommandLine.arguments.contains("-sheet"))
            } else {
                app
            }
        #else
            app
        #endif
    }

    private var app: some View {
        RootView(session: session).environment(delegate.push)
    }
}

/// Signed out: the first setup, or the sign-in screen once that's finished. Signed in: Today.
struct RootView: View {
    let session: SessionStore?
    @State private var setup = SetupGate()
    @Environment(PushNotifications.self) private var push

    var body: some View {
        Group {
            switch setup.screen(for: session?.state) {
            case .setup:
                FirstSetup(session: session, onSaved: setup.saved, onEnd: { setup.finish(asksToNotify: $0) })
            case .signIn:
                SignInView(session: session)
            case .loading:
                ProgressView()
            case .home(let userID):
                if let session {
                    // A new identity per user, so a different user never sees the last one's answer.
                    HomeView(
                        api: session.api, account: userID.uuidString, isTestUser: session.isTestUser,
                        copySaved: session.copySaved, asksToNotify: $setup.asksToNotify,
                        offersTour: $setup.offersTour, signOut: session.signOut
                    )
                    .id(userID)
                    // For Settings › Staging's "Copy sign-in for the chat inspector" (StagingTodayGroup).
                    .environment(session)
                }
            }
        }
        // On the Group, not a single screen, so following the session never stops when the screen changes.
        .task { await session?.watch() }
        // Signed out (by hand, expired or the account deleted): this phone stops getting that account's pings.
        .onChange(of: session?.state) { _, state in
            setup.follow(state)
            if state == .signedOut { push.signedOut() }
        }
    }
}
