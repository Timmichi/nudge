import SwiftUI

@main
struct NudgeApp: App {
    var body: some Scene {
        WindowGroup {
            SignInView(config: AppConfig.current)
        }
    }
}
