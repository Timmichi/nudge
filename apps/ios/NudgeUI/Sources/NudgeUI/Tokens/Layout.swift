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

    /// Holding a bubble and dropping it on an action (spec F6): the motion prototype's numbers, to tune on a phone.
    public enum Hold {
        /// Held still means the finger moves less than this, in points, before the 0.2 s are up.
        public static let stillWithin: CGFloat = 12
        /// The friend a held bubble is for, large behind the bubbles: their photo's size on the board, and where its
        /// centre sits, as a share of the board's height.
        public static let friendSize: CGFloat = 150
        public static let friendHeight: CGFloat = 0.66
        /// Over an action, its pill stays behind as a ghost at this opacity, and the other pills dim to this.
        public static let ghostOpacity: Double = 0.35
        public static let dimOpacity: Double = 0.3
        /// A lifted bubble grows to this, and is solid: the others are pushed off it, it isn't pushed.
        public static let liftScale: CGFloat = 1.08
        /// Over an action it shrinks behind the pill, so the words stay readable: drawn at this share of its lifted
        /// size, and pushing the others with this share of its lifted radius.
        public static let overAction: CGFloat = 0.5
        public static let overActionRadius: CGFloat = 0.62
        /// While one is held, the others shrink to this, rise to this share of their height on the board, and fade to
        /// this, leaving the space for the friend and the actions.
        public static let stagedScale: CGFloat = 0.78
        public static let stagedRise: CGFloat = 0.72
        public static let stagedOpacity: Double = 0.16
        /// How near, in points, the finger must be to an action's spot to be over it. The right-hand actions are
        /// bigger pills and catch from further away.
        public static let dropRadius: CGFloat = 80
        public static let dropReachRight: CGFloat = 1.4
        /// Once over an action, the bubble eases onto the finger: this share of where it was grabbed is kept.
        public static let pullOverAction: CGFloat = 0.3
        /// Let go anywhere else and it springs back.
        public static let returnSpring = Animation.spring(response: 0.38, dampingFraction: 0.72)
        /// An action's pill jumping up to the top, and back.
        public static let hoverSpring = Animation.spring(response: 0.25, dampingFraction: 0.7)
        /// How strong each haptic is, 0 to 1: lifting, coming over an action, and leaving one.
        public static let liftHaptic: CGFloat = 0.45
        public static let overHaptic: CGFloat = 0.8
        public static let offHaptic: CGFloat = 0.3
        /// Dropped on a set-aside action (Skip, Not today): one soft tap.
        public static let setAsideHaptic: CGFloat = 0.45
    }
}
