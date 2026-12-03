import SwiftUI

@main
struct NudgeApp: App {
    /// Nil when this build's addresses are missing; the sign-in screen then says so.
    /// Also nil while unit tests run inside the app, so they never reach staging or the Keychain.
    @State private var session = isRunningTests ? nil : AppConfig.current.map { SessionStore(config: $0) }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session)
        }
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
            case .signedIn:
                if let session {
                    HomeView(api: session.api)
                }
            }
        }
        // On the Group, not a single screen, so following the session never stops when the screen changes.
        .task { await session?.watch() }
    }
}
