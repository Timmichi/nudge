import NudgeUI
import SwiftUI

@main
struct NudgeApp: App {
    /// Nil when this build's addresses are missing; the sign-in screen then says so.
    /// Also nil while unit tests run inside the app, so they never reach staging or the Keychain.
    @State private var session: SessionStore?

    #if DEBUG
        /// Launched with -gallery, -components or -today: show a gallery or sample screen only.
        private static var isGalleryLaunch: Bool {
            ["-gallery", "-components", "-today"].contains { CommandLine.arguments.contains($0) }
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
            #if DEBUG
                // Xcode builds launched with -gallery (tokens) or -components (add -sheet to open the sample sheet) show NudgeUI's
                // galleries instead of the app (spec Q28); -today shows Today with sample bubbles (add -empty for the empty Today). None of them start the
                // session or Sentry.
                if CommandLine.arguments.contains("-gallery") {
                    TokensGallery()
                } else if CommandLine.arguments.contains("-today") {
                    if CommandLine.arguments.contains("-empty") { EmptyTodayView() } else { TodayView.sample }
                } else if CommandLine.arguments.contains("-components") {
                    ComponentsGallery(showSheet: CommandLine.arguments.contains("-sheet"))
                } else {
                    app
                }
            #else
                app
            #endif
        }
    }

    private var app: some View {
        RootView(session: session)
            #if NUDGE_TEST_ERROR_BUTTON
                .safeAreaInset(edge: .bottom) { SendTestErrorButton() }
            #endif
    }
}

/// Signed out: the sign-in screen. Signed in: the empty page.
struct RootView: View {
    let session: SessionStore?

    var body: some View {
        Group {
            switch session?.state {
            case nil, .signedOut:
                SignInView(session: session)
            case .loading:
                ProgressView()
            case .signedIn(let userID):
                if let session {
                    // A new identity per user, so a different user never sees the last one's answer.
                    #if DEBUG
                        HomeView(api: session.api, signOut: session.signOut).id(userID)
                    #else
                        HomeView(api: session.api).id(userID)
                    #endif
                }
            }
        }
        // On the Group, not a single screen, so following the session never stops when the screen changes.
        .task { await session?.watch() }
    }
}
