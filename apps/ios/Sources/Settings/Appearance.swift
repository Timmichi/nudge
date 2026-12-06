import SwiftUI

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

    /// What the app asks iOS for; `nil` follows the phone.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
