import SwiftUI

/// Colours from the final screens' variables (nudge-v1-final.pen). Each has a light value from the designs and a
/// dark value proposed here: the dark-mode board isn't decided yet, so dark is a starting point for review.
public enum NudgeColor {
    /// The page behind everything.
    public static let background = Color(light: 0xEAF1F9, dark: 0x0E1626)
    /// A slightly deeper page, for areas set back from the background.
    public static let backgroundDeep = Color(light: 0xDCE6F2, dark: 0x0A111F)
    /// Cards, fields and solid buttons.
    public static let paper = Color(light: 0xFFFFFF, dark: 0x18233B)
    /// Main text.
    public static let ink = Color(light: 0x1C2742, dark: 0xE6EDF9)
    /// Secondary text.
    public static let inkSoft = Color(light: 0x5E6A85, dark: 0xA8B4CC)
    /// Quiet text and unselected icons.
    public static let quiet = Color(light: 0x9AA3B8, dark: 0x6F7A92)
    /// Hairlines between rows.
    public static let line = Color(light: 0xE3E7EE, dark: 0x2A3650)
    /// Promises, the main button, the selected tab.
    public static let maroon = Color(light: 0xB3264F, dark: 0xC23D66)
    /// Nudges: their stamps and labels.
    public static let blue = Color(light: 0x3D6FC4, dark: 0x86AEF5)
    /// Words in nudge blue on glass (a little darker, to stay readable).
    public static let blueText = Color(light: 0x2F5FB3, dark: 0x9DBEF7)
    /// Done and kept.
    public static let sage = Color(light: 0x5E9A72, dark: 0x7DBB91)
    /// Stars, birthdays and quests.
    public static let gold = Color(light: 0xE8B04A, dark: 0xF2C46A)
    /// Warnings that aren't errors.
    public static let coral = Color(light: 0xFF7A59, dark: 0xFF9479)
    /// Words for things that can't be undone ("Delete account" in Settings).
    public static let danger = Color(light: 0xC0392B, dark: 0xE5675A)
    /// The fill behind white words on a button that can't be undone: darker in dark mode so the words stay readable
    /// (4.6:1).
    public static let dangerFill = Color(light: 0xC0392B, dark: 0xC94A3D)
    /// The dark card for today in the day strip.
    public static let night = Color(light: 0x1C2742, dark: 0x26324F)

    /// Today's sky: top, middle (at 55%) and bottom of the page gradient.
    public static let sky = LinearGradient(
        stops: [
            .init(color: Color(light: 0x9CC8F2, dark: 0x13203A), location: 0),
            .init(color: Color(light: 0xD6E7F8, dark: 0x101A2E), location: 0.55),
            .init(color: Color(light: 0xFFFFFF, dark: 0x0E1626), location: 1),
        ],
        startPoint: .top, endPoint: .bottom)
}

extension Color {
    /// A colour that follows light and dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(
            uiColor: UIColor { traits in
                UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
            })
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}
