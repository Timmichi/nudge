import SwiftUI

/// Spacing steps used across the screens.
public enum NudgeSpace {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 20
    public static let xxl: CGFloat = 24
    /// The page's side margin.
    public static let page: CGFloat = 20
}

/// Corner radii from the final screens.
public enum NudgeRadius {
    /// Sheets.
    public static let sheet: CGFloat = 44
    /// Rows in lists (Coming up).
    public static let row: CGFloat = 20
    /// Day strip cards and pills.
    public static let card: CGFloat = 22
    /// Fields and cards inside sheets.
    public static let field: CGFloat = 16
    /// Small tags and chips' inner parts.
    public static let small: CGFloat = 10
}

/// Motion numbers from the motion prototype, written in spec F3 and F6.
public enum NudgeMotion {
    /// A bubble landing in place after a scroll: 0.2 s, damping 0.7.
    public static let land = Animation.spring(response: 0.2, dampingFraction: 0.7)
    /// Hold still this long to lift a bubble (moving sooner scrolls, letting go sooner taps).
    public static let holdToLift: Duration = .milliseconds(200)
    /// A lifted bubble must stay over an action this long before the action is live.
    public static let armAction: Duration = .milliseconds(300)
    /// How long Undo stays on a toast.
    public static let undoWindow: Duration = .seconds(6)
    /// The Kept your word pill slides in this long after the done pill.
    public static let bonusDelay: Duration = .milliseconds(400)
    /// Finger travel that scrolls past one bubble.
    public static let travelPerBubble: CGFloat = 55
    /// A gentle default for things appearing and settling.
    public static let settle = Animation.smooth(duration: 0.3)
}
