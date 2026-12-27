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
    /// Today: the clear gap around the line under the bubbles (the one-time hint, or the strip's pill), above the
    /// reminders tray and below the lowest bubble; about the space between two bubbles.
    public static let underBubbles: CGFloat = 20
}

/// The space in every sheet, so each one is laid out the same (Tim, 2026-12-14: "not a good consistency on these
/// cards"), with more room all round (board "Exploring · sheet glass and spacing", decided 2026-12-15: "the padding
/// is not enough"). `NudgeSheet` applies them; a sheet's own content only uses `between` and `buttonGap`.
public enum NudgeSheetSpace {
    /// The sheet's side margin, for its words and its buttons.
    public static let side: CGFloat = 24
    /// From the sheet's top edge to the eyebrow; the grabber sits in it. Clear of the 44 pt corner's curve.
    public static let top: CGFloat = 30
    /// Eyebrow to title.
    public static let eyebrowToTitle: CGFloat = 10
    /// Title to the words under it.
    public static let titleToMessage: CGFloat = 8
    /// Between the rest: the words to the first field, field to field, and the eyebrow to the first field on a sheet
    /// with no title.
    public static let between: CGFloat = 16
    /// Inside a field, between its edge and its label and value.
    public static let insideField: CGFloat = 16
    /// How far in from a page's left edge a swipe back starts (a page inside a sheet, 2026-12-16).
    public static let backSwipeEdge: CGFloat = 20
    /// The last thing above the buttons to the first button.
    public static let toButtons: CGFloat = 28
    /// Between buttons, stacked or side by side.
    public static let buttonGap: CGFloat = 12
    /// Under the last button, above the bottom's safe area. The floating sheet's own safe area adds the rest, so the
    /// gap you see under the last button is about the same as the one above the eyebrow.
    public static let bottom: CGFloat = 4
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
extension EnvironmentValues {
    /// This tab's page is the one showing. The app keeps every tab's page mounted (spec 009), so a hidden page keeps its
    /// scroll and state; while this is false, art that moves on its own (the header's flame and star, the strip's
    /// hints) holds still, as with Reduce Motion, so a hidden page draws nothing. True outside the tabs (previews).
    @Entry public var tabShown = true
}

public enum NudgeMotion {
    /// A bubble landing in place after a scroll: 0.2 s, damping 0.7.
    public static let land = Animation.spring(response: 0.2, dampingFraction: 0.7)
    /// Hold still this long to lift a bubble (moving sooner scrolls, letting go sooner taps).
    public static let holdToLift: Duration = .milliseconds(200)
    /// A lifted bubble must stay over an action this long before the action is live.
    public static let armAction: Duration = .milliseconds(300)
    /// How long Undo stays on a toast.
    public static let undoWindow: Duration = .seconds(6)
    /// The Kept your word pill slides in this long after the done pill (spec F4, Tim 2026-12-14).
    public static let bonusDelay: Duration = .milliseconds(1500)
    /// Finger travel that scrolls past one bubble.
    public static let travelPerBubble: CGFloat = 55
    /// A page sliding in or back inside a sheet (the Day page, 2026-12-16), with the sheet growing in the same motion:
    /// close to iOS's own push. A plain fade with Reduce Motion.
    public static func page(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.9)
    }
    /// A gentle default for things appearing and settling.
    public static let settle = Animation.smooth(duration: settleTime)
    public static let settleTime: TimeInterval = 0.3
    /// What comes in once there is room for it, and goes before the room does, so words are never cut or crossed.
    public static var makingRoom: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.16)),
            removal: .opacity.animation(.easeOut(duration: 0.08)))
    }
    /// The pill under the day strip springs in and eases out (the motion prototype's).
    public static let pillIn = Animation.spring(pillInSpring)
    /// How long the pill takes to come to rest as it springs in.
    public static let pillInTime = pillInSpring.settlingDuration
    private static let pillInSpring = Spring(response: 0.35, dampingRatio: 0.8)
    public static let pillOut = Animation.easeOut(duration: 0.3)
    /// The keyboard's own curve, for what rises and falls with it: the reminders tray while a row's words change. iOS
    /// gives the keyboard's time as it moves (0.38 s on an iPhone 18 Pro); without it, that's the time. The curve is
    /// the usual match for the keyboard's: fast out, a long soft landing.
    public static func keyboard(_ time: Double? = nil) -> Animation {
        .timingCurve(0.38, 0.7, 0.125, 1, duration: time ?? 0.38)
    }
    /// How long Today's one-time hint holds the line under the bubbles before it fades (Tim, 2026-12-13; tune it
    /// after trying it on a phone).
    public static let hintStays: Duration = .seconds(8)
    /// The app's frame (spec 009): one spring for the tabs' sliding pill, the bottom's glass, the box, search and the
    /// drawer; a plain fade with Reduce Motion. The prototype's was response 0.42, damping 0.82, whose small bounce left
    /// Today's bottom row creeping into place for about 0.2 s more; this one keeps nearly its pace with almost no bounce
    /// (Tim, 2026-12-20).
    public static func chrome(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.92)
    }

    /// A page growing out of the action bar's box, pill or orb, and shrinking back into it (the chat; Tim, 2026-12-18):
    /// a little slower than the frame's spring and with less bounce, since it crosses the whole screen. A plain fade
    /// with Reduce Motion.
    public static func grow(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.9)
    }

    /// A bubble sent to another day with Not today floats into that day's pill in the strip (Tim, 2026-12-22: "it should
    /// float off the screen to the right"): easing in and out over 0.45 s, since on a spring such as `grow` it was there
    /// in a quarter of a second, too fast to follow; bowing this far right on its way, in points, and shrinking to a
    /// photo's size. The pill gives a small pop (`land`, to this scale) as it arrives, this long after it set off, just
    /// before it has faded. A plain fade with Reduce Motion.
    public static let sent = Animation.easeInOut(duration: 0.45)
    public static let sentBow: CGFloat = 60
    public static let sentSize: CGFloat = 20
    public static let sentLands = Duration.milliseconds(380)
    public static let landedPop: CGFloat = 1.12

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
        /// Bubbles that end up closer than this, as a share of touching, don't fit together: they scroll sideways instead.
        public static let fitsAt: CGFloat = 0.9
        public static let pushPasses = 3
        /// A new bubble grows in from this size, easing in at this rate a second.
        public static let growFrom: CGFloat = 0.2
        public static let growRate: Double = 8
        /// Faster than this, in points a second, the board runs at full frame rate; slower, at 30 fps to save
        /// battery. With Reduce Motion on, nothing floats.
        public static let busySpeed: CGFloat = 6
        /// The movement is worked out in steps this long, in seconds, however often the screen draws.
        public static let stepTime: Double = 1.0 / 120
        /// How long another day's bubbles are run, unseen, to come to rest before they slide in.
        public static let settleTime: Double = 3
    }

    /// Holding a bubble and dropping it on an action (spec F6): the motion prototype's numbers, to tune on a phone.
    public enum Hold {
        /// Held still means the finger moves less than this, in points, before the 0.2 s are up.
        public static let stillWithin: CGFloat = 12
        /// The hold stage (the motion prototype's layout): the space from `stageTop` below the board's top down to the
        /// tab bar, the reminders tray and action bar hidden. The gap keeps the stage clear of the day strip, as in the
        /// prototype. The friend a held bubble is for stands in it, behind the bubbles: their
        /// photo's diameter as a share of the stage's width (at most this share of its height), and its centre as
        /// shares of the stage: across the middle, no name beside it (Tim, 2026-12-13).
        public static let stageTop: CGFloat = 48
        public static let friendWidth: CGFloat = 0.46
        public static let friendMaxHeight: CGFloat = 0.36
        public static let friendCentre = CGPoint(x: 0.5, y: 0.64)
        /// The top line ("Drag onto an action", or "Let go: …"), centred just under the day strip (Tim, 2026-12-13):
        /// the "Let go" pill's height.
        public static let bannerHeight: CGFloat = 38
        /// The action pills: their height, and the right-hand ones end this far in from the right edge. Setting aside
        /// is tucked against the left edge.
        public static let pillHeight: CGFloat = 30
        public static let pillEdge: CGFloat = 16
        /// While a bubble is held, the day strip dims to this.
        public static let stripDim: Double = 0.3
        /// Any bubble picked up becomes this size, in points on screen, whatever its words.
        public static let heldSize: CGFloat = 150
        /// The reminders tray and action bar fade out and back in this fast.
        public static let stageFade = Animation.easeOut(duration: 0.25)
        /// After a hold the board's edge moves back up over the tray this slowly, slow at first, so a bubble let go
        /// low is home before the edge reaches it (the return spring takes about 0.9 s).
        public static let clipReturn = Animation.easeIn(duration: 0.9)
        /// A bubble let go (and any it pushed off the board) springs home for at most this long, in seconds, as long as
        /// the clip takes; then the board's bounds hold it, even if its neighbours keep pushing.
        public static let springBack: Double = 0.9
        /// After that, how long one still past an edge takes to ease back onto the board.
        public static let boundsBack: Double = 0.5
        /// Everyone home after a hold: how long the bubbles take to push each other at full strength again.
        public static let pushBack: Double = 0.6
        /// Let go with nothing answered, every bubble glides back to where it was before the lift without pushing the
        /// others, for at most this long, in seconds; then they push again wherever they are.
        public static let homeBy: Double = 2
        /// A ghost pill's dashed edge: its width and dashes.
        public static let ghostEdge: CGFloat = 1.5
        public static let ghostDash: [CGFloat] = [4, 3]
        /// An action pill's soft shadow, and the "Let go" pill's glow: blur and drop.
        public static let pillShadow = CGSize(width: 4, height: 3)
        public static let bannerGlow = CGSize(width: 12, height: 4)
        /// The "Let go" pill grows into place from this size.
        public static let bannerFrom: CGFloat = 0.7
        /// Over an action, its pill stays behind as a dashed ghost at this opacity, and the other pills dim to this.
        public static let ghostOpacity: Double = 0.75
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
        /// How far outside an action's pill, in points, the finger still counts as on it: a fingertip's slack, so the
        /// pill is the target and nothing beside it is (Tim, 2026-12-14). The prototype caught from 80 pt round each
        /// spot (112 on the right), which lit an action with the bubble clearly off its pill.
        public static let dropSlop: CGFloat = 12
        /// Once over an action, the bubble eases onto the finger: this share of where it was grabbed is kept.
        public static let pullOverAction: CGFloat = 0.3
        /// Let go anywhere else and it springs back.
        public static let returnSpring = Animation.spring(response: 0.38, dampingFraction: 0.72)
        /// An action's pill jumping up to the top, and back.
        public static let hoverSpring = Animation.spring(response: 0.25, dampingFraction: 0.7)
        /// Picking a bubble up: it grows to its held size (the motion prototype's).
        public static let liftSpring = Animation.spring(response: 0.3, dampingFraction: 0.8)
        /// The "Let go: …" pill growing in, and changing from one action to another (the prototype's).
        public static let bannerSpring = Animation.spring(response: 0.28, dampingFraction: 0.75)
        /// The other bubbles dimming as one is lifted, and coming back (the prototype's).
        public static let stagedFade = Animation.easeInOut(duration: 0.3)
        /// A bubble that is answered swells to this and fades as it leaves, this fast (the prototype's).
        public static let leaveScale: CGFloat = 1.35
        public static let leave = Animation.easeOut(duration: 0.28)
        /// After a drop on Promise, the bubble floats home for this long before the card comes up (the prototype's).
        public static let sheetAfterDrop = Duration.milliseconds(300)
        /// How strong each haptic is, 0 to 1: lifting, coming over an action, and leaving one.
        public static let liftHaptic: CGFloat = 0.45
        public static let overHaptic: CGFloat = 0.8
        public static let offHaptic: CGFloat = 0.3
        /// Dropped on a set-aside action (Skip, Not today): one soft tap.
        public static let setAsideHaptic: CGFloat = 0.45
    }

    /// The done moment (spec F3 and F7): the motion prototype's numbers, to tune on a phone.
    public enum Done {
        /// Where a bubble is done, stars and sparks burst out this far, in points, and are gone after `burstLife`.
        /// Kept your word's second beat bursts bigger, in gold.
        public static let burstCount = 22
        public static let burstPower: CGFloat = 140
        public static let bigBurstCount = 44
        public static let bigBurstPower: CGFloat = 230
        public static let burstLife: Duration = .milliseconds(1500)
        /// Each piece's size in points, how fast it falls (points per second squared), and how long it takes to fly out.
        public static let pieceSize: ClosedRange<CGFloat> = 7...17
        public static let fall: CGFloat = 140
        public static let flyOut: Double = 0.45
        /// A ring pushing out from the burst: how long it takes to fade, its size and line as it starts, and how many
        /// times bigger it ends.
        public static let shockwave: Double = 0.6
        public static let ringSize: CGFloat = 60
        public static let ringLine: CGFloat = 6
        public static let ringGrowth: CGFloat = 4.5
        /// The stars earned fly up to the stars chip: one star for every `starsPerPiece`, at least `minPieces` and at
        /// most `maxPieces`; the first leaves after `starDelay` s, the rest `starGap` s apart, each flying for `starFlight` s.
        public static let starsPerPiece = 5
        public static let minPieces = 3
        public static let maxPieces = 8
        public static let starDelay: Double = 0.25
        public static let starGap: Double = 0.06
        public static let starFlight: Double = 0.55
        /// Each star starts up to `starScatter` points from the burst and arcs this high above the straight line.
        public static let starScatter: CGFloat = 24
        public static let starLift: ClosedRange<CGFloat> = 60...140
        /// Kept your word's bonus flies up in this many stars, the first after `bonusStarDelay` s.
        public static let bonusPieces = 5
        public static let bonusStarDelay: Double = 0.15
        /// How strong Kept your word's two firm taps are, 0 to 1.
        public static let bonusHaptic: Double = 1
    }

    /// The all-clear moment (spec F3): the motion prototype's numbers, to tune on a phone. Times in seconds from the
    /// moment's start: the friends done today bloom out, gather and spiral in, a star blinks at the centre, and
    /// "All clear" settles.
    public enum AllClear {
        /// It starts this long after the last bubble is answered, once that bubble's own done moment has played.
        public static let after: Duration = .milliseconds(1400)
        /// The friends' circles, in points; they grow in over `faceIn` s and shrink away over `faceOut` s.
        public static let faceSize: CGFloat = 58
        public static let faceIn: Double = 0.5
        public static let faceOut: Double = 0.35
        /// Where it plays, as a share of Today's height, and how far below that the words sit.
        public static let center: CGFloat = 0.4
        public static let wordsBelow: CGFloat = 0.12
        /// The blinking star's gold glow, in points.
        public static let glow: CGFloat = 24
        /// The bloom reaches its full size by this time, and gathering in takes `gatherTime` s.
        public static let bloomed: Double = 0.9
        public static let gatherTime: Double = 0.4
        public static let gather: Double = 1.2
        public static let collapse: Double = 1.6
        public static let blink: Double = 1.95
        public static let settle: Double = 2.2
        public static let settled: Double = 2.6
        /// How far from the centre the faces bloom out, and how far in they gather before collapsing.
        public static let bloomRadius: CGFloat = 96
        public static let gatherRadius: CGFloat = 84
        /// How far they tremble while they gather and collapse, in points.
        public static let shake: CGFloat = 5
        /// The words "All clear" stay this long before Today goes quiet.
        public static let hold: Duration = .milliseconds(2500)
        /// The haptic (spec F3, one pattern used nowhere else): four rising taps during the bloom; a hum as they gather
        /// and a swell as they collapse; one hard hit at the blink; a soft landing as the words settle.
        public static let tapStart: Double = 0.55
        public static let tapEnd: Double = 0.9
        public static let tapSharpness: Double = 0.45
        public static let tapSpacing: Double = 0.09
        public static let swellFrom: Double = 0.35
        public static let swellTo: Double = 1
        public static let blinkIntensity: Double = 1
        public static let blinkSharpness: Double = 0.8

        // The film's own numbers (`AllClearFilm`). The ones above are the moment Today plays until it uses the film.
        /// The bubble grows from nothing, then the sky inside it spreads from `fillsAt`, taking `fill` s.
        public static let swell = Animation.spring(response: 0.55, dampingFraction: 0.72)
        public static let fillsAt: Double = 0.3
        public static let fill: Double = 0.55
        /// The film starts to move, a little faster than it was made.
        public static let filmAt: Double = 0.45
        public static let rate: Double = 1.15
        /// The film's bubble bursts, Nudge touches the ground, and the words come up. The two films differ a little.
        public static func popFilm(dark: Bool) -> Double { dark ? 1.42 : 1 }
        public static func landingFilm(dark: Bool) -> Double { dark ? 2.13 : 2.25 }
        public static let wordsFilm: Double = 2.28
        /// When something `film` seconds into the film happens in the moment.
        public static func time(ofFilm film: Double) -> Double { filmAt + film / rate }
        /// The letters spring up one after another; the line under them fades in after `lineAfter` s.
        public static let letter = Animation.spring(response: 0.42, dampingFraction: 0.52)
        public static let letterGap: Double = 0.035
        public static let lineAfter: Double = 0.45
        /// The last picture stays this long, then the moment fades to Today over `fade` s.
        public static let stays: Double = 1.1
        public static let fade: Double = 0.45
        /// With Reduce Motion, the last picture and its words stay this long.
        public static let stillHold: Double = 2.5
        /// A film that isn't ready by now is skipped: Today is there instead.
        public static let loadWithin: Double = 1
        /// The haptic: a hum up to `humPeak` as the bubble grows, a crisp tap at the pop, a firm low hit at the landing
        /// and a small tick for each letter.
        public static let hum: Double = 1
        public static let humPeak: Double = 0.45
        public static let popIntensity: Double = 0.55
        public static let landingIntensity: Double = 1
        public static let tickIntensity: Double = 0.25
        /// The first tick comes this long after the words start, clear of the landing.
        public static let tickAfter: Double = 0.12
    }

    /// Swiping a reminder in the tray (Tim, 2026-12-21: "the same feel as the motion prototype"): the prototype's
    /// numbers. Right past `completeAt` points ticks it, with some pull past that; left past `deleteShare` of the row's
    /// width deletes it.
    public enum Swipe {
        public static let completeAt: CGFloat = 90
        public static let deleteShare: CGFloat = 0.42
        /// How much of the finger's travel past `completeAt` the row still follows.
        public static let pull: CGFloat = 0.35
        /// The colour behind the row is full strength this far out.
        public static let revealFull: CGFloat = 40
        /// How much of the red also lies under a row swiped to delete, so its see-through fill turns pink (Tim,
        /// 2026-12-23: "kind of like a hazy red"). The prototype has all of it, under a row less see-through.
        public static let haze: Double = 0.3
        /// How much green fills the row at the tick line, and its words and icons turn white past `whiteAt`. All of it,
        /// so the row and the green it uncovers become one piece (Tim, 2026-12-22; the prototype stops at 0.9).
        public static let fill: Double = 1
        /// A done one, swiped right to bring it back, fills only this much.
        public static let fillBack: Double = 0.35
        public static let whiteAt: Double = 0.6
        /// A deleted row slides this far past the tray's edge.
        public static let outPast: CGFloat = 40
        /// A short swipe springs back; the icon behind pops as the row crosses the line.
        public static let back = Animation.spring(response: 0.3, dampingFraction: 0.7)
        public static let pop = Animation.spring(response: 0.25, dampingFraction: 0.6)
        /// Ticked, the row springs home showing its tick.
        public static let ticked = Animation.spring(response: 0.3, dampingFraction: 0.65)
        /// Deleted, the row slides out of its place; then it fades and shrinks a little as the rows below close up.
        public static let outTime: Duration = .milliseconds(180)
        public static let out = Animation.easeIn(duration: 0.18)
        public static let leave = Animation.spring(response: 0.35, dampingFraction: 0.85)
    }
}

/// Today's board of bubbles.
public enum NudgeBoard {
    /// How far above its top edge the board still draws, so glows and soft shadows there (the "Let go" pill's maroon
    /// glow, a faded bubble's rim) fade out instead of stopping on a straight line (Tim, 2026-12-13). Room for the pill's
    /// glow: it sits `NudgeSpace.s` under the edge and glows about as far as its radius.
    public static let topBleed: CGFloat = 16
    /// How far below the board a bubble's shadow may reach, so it fades out instead of ending in a straight line above
    /// the buttons. The bubble itself stops at the board's floor.
    public static let shadowBleed: CGFloat = 56
    /// While swiping to another day, its cue sits this far above the middle of the space from the day strip down to the
    /// screen's bottom, and this far in from the screen's edge (the motion prototype's `pageCue`).
    public static let cueRise: CGFloat = 60
    public static let cueEdge: CGFloat = 10
    /// Until someone has changed day, the next day's name peeks in this far above that middle (the prototype's).
    public static let peekRise: CGFloat = 40
    /// The prototype keeps this much under the strip for its pills before its board starts; the cue and the peek are
    /// placed in the middle of the space below it, as there, so they sit at the same height on the screen.
    public static let pillRoom: CGFloat = 55
}

/// The room round a star or flame and its number: the header's pill, the drawer's chips and a bubble's "★ 40". A little
/// roomier than the pen's Header (stars chip: gap 6, sides 14), because Tim found them squished on his phone
/// (2026-12-13).
public enum NudgeCount {
    /// Between a chip's art and its number.
    public static let chipGap: CGFloat = 6
    /// Inside a chip, before the art and after the number.
    public static let chipSide: CGFloat = 16
    /// Between the streak and the stars in Today's pill.
    public static let pillGap: CGFloat = 14
    /// How far the glow of a finished day reaches past the flame and its number, inside Today's pill.
    public static let glowSide: CGFloat = 6
    public static let glowAbove: CGFloat = 9
    /// Between a bubble's star and its number.
    public static let bubbleGap: CGFloat = 5
}

/// The app's frame's sizes (spec 009, from the motion prototype at 74e433d2).
public enum NudgeChrome {
    /// The tab capsule's height.
    public static let tabsHeight: CGFloat = 64
    /// The row above the tabs: the action bar's pill, the orb, the reminders and search buttons.
    public static let rowHeight: CGFloat = 50
    /// Between the bottom's pieces.
    public static let gap: CGFloat = 8
    /// The bottom's side margin.
    public static let side: CGFloat = 16
    /// The box and search, docked on the keyboard: this far from its sides and above it, like the keyboard's own inset.
    public static let keyboardInset: CGFloat = 8
    /// The menu button, across, and the height of the streak and stars' pill on the same row.
    public static let menuSide: CGFloat = 44
    /// The header's side margin.
    public static let headerSide: CGFloat = 22
    /// Where a pill comes to rest on Notes, from the top of the page: under the header.
    public static let underHeader: CGFloat = NudgeSpace.xxl * 4
    /// Clear space between a list's filters and a pill on Coming up and Friends: what Today's pill has under its day
    /// strip (Tim, 2026-12-26: it sat too close to the filters).
    public static let underFilters: CGFloat = underDays + NudgeSpace.xs
    /// An iPhone 13 mini's width. A screen narrower than this has Display Zoom on (320 pt).
    public static let narrowScreen: CGFloat = 375
    /// Clear space under the day strip, before the board (Tim, 2026-12-23).
    public static let underDays: CGFloat = 22
    /// What the bottom takes on every tab, above the home indicator: the row and the tabs. Today's board keeps clear of
    /// it.
    public static let bottomHeight: CGFloat = rowHeight + gap + tabsHeight
}
