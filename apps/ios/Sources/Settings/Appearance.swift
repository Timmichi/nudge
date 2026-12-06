import UIKit

/// Settings › Appearance: follow the phone, or always light or dark (spec F1). Kept on the phone, not the server.
enum Appearance: String, CaseIterable {
    case system, light, dark

    /// Where the choice is kept (`@AppStorage`).
    static let storageKey = "appearance"

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    private var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Sets the look on the app's windows, sheets included. On the window rather than SwiftUI's
    /// `preferredColorScheme`, which doesn't always let go when you go back to System.
    @MainActor func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}
