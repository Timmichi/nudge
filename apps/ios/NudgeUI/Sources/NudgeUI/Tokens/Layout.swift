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

    /// Today's bubbles' soft physics (spec F3): the motion prototype's numbers, to tune on a phone.
    public enum Bubbles {
        /// How hard a bubble is pulled toward its spot, per second squared, and how much its speed is damped per
        /// second: a soft spring that overshoots a little (damping ratio about 0.7).
        public static let stiffness: CGFloat = 40
        public static let damping: CGFloat = 9
        /// The gentle bob up and down: how far, in points, and how fast, in radians a second. Each bubble's bob is
        /// offset by its spot's x (radians a point), so they don't move in step.
        public static let floatHeight: CGFloat = 4
        public static let floatSpeed: Double = 0.7
        public static let floatOffset: Double = 0.05
        /// Overlapping bubbles push apart until their centres are this share of their radii apart (a slight overlap
        /// is allowed, so they nestle), in this many passes a frame.
        public static let pushTo: CGFloat = 0.94
        public static let pushPasses = 3
        /// A new bubble grows in from this size, easing in at this rate a second.
        public static let growFrom: CGFloat = 0.2
        public static let growRate: Double = 8
        /// Faster than this, in points a second, the board runs at full frame rate; slower, at 30 fps to save
        /// battery. With Reduce Motion on, nothing floats.
        public static let busySpeed: CGFloat = 6
    }
}
