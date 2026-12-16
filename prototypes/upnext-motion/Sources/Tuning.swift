import SwiftUI
import Observation

/// Every number the motion depends on, editable live from the tuning panel.
/// Defaults come from the spec (F3, F6, F7) where it has one; the rest are first guesses to tune on a phone.
@Observable final class Tuning {
    // Hold and drop (F6)
    var holdDelay: Double = 0.2
    var liftScale: Double = 1.08
    var fadeOthers: Double = 0.16
    var dropRadius: Double = 80
    /// How hovering an action looks: 0 grows in place, 1 jumps to the top leaving a ghost,
    /// 2 like 1 but setting aside stays put and quiet.
    var hoverStyle: Int = 1
    /// When a bubble lifts already on an action: 0 hold there to activate, 1 live right away.
    var liftOnAction: Int = 0
    var dwellTime: Double = 0.3
    var returnResponse: Double = 0.38
    var returnDamping: Double = 0.72
    var liftHaptic: Double = 0.45
    var hoverHaptic: Double = 0.8
    var hapticStrength: Double = 1.0

    // Spin (F3)
    var spinDistance: Double = 55
    var spinResponse: Double = 0.2
    var spinDamping: Double = 0.7

    // All clear (F3): bloom 0–1.2 s, collapse 1.6–1.95 s, blink 1.95–2.2 s, settle 2.2–2.6 s
    var allClearSpeed: Double = 1.0
    var tapStart: Double = 0.55
    var tapEnd: Double = 0.9
    var tapSharpness: Double = 0.45
    var tapSpacing: Double = 0.09
    var swellFrom: Double = 0.35
    var swellTo: Double = 1.0
    var shake: Double = 1.0
    var shakeDistance: Double = 5
    var blinkIntensity: Double = 1.0
    var blinkSharpness: Double = 0.8

    // Kept your word, the second beat (F7)
    var bonusDelay: Double = 1.3
    var jumpHeight: Double = 24
    var bonusHaptic: Double = 1.0

    // Streak flicker (F7): after 6pm every 8 s, after 9pm every 4 s
    var evening: Bool = false
    var late: Bool = false
    var flickerInterval: Double = 8
    var lateFlickerInterval: Double = 4
    var flickerScale: Double = 1.15
    var flickerAngle: Double = 8

    // Streak flame and star (F7): tiers at 7, 30, 100, 365 days; milestones 3, 7, 14, 30, 50, 100, 200, 365, then every 100
    var streakDays: Int = 41
    var passesLeft: Int = 1
    var perfectMonth: Bool = false
    var streakSwell: Double = 1.3
    var streakHop: Double = 5
    var wispWidth: Double = 1.4
    var wispRise: Double = 26
    var starGlow: Double = 1.0

    // Streak moments (F7 tasks 9 and 10), tried from the streak panel (hold the streak chip).
    /// What the chip shows: 0 going, 1 warning, 2 waiting on yesterday (yesterday still needs answers; the flame
    /// rests, faded), 3 no streak (0).
    var chipState: Int = 0
    /// The best streak, kept when one ends.
    var streakBest: Int = 41
    /// Why the warning shows: 0 yesterday was missed (all day), 1 it's after 6pm and something on Today is open.
    var warnWhy: Int = 0
    /// Minutes until it's lost (the day ends at 3 AM). From 2 hours left the flame looks unwell and pulses; from
    /// 1 hour the wind comes in and it starts to go out, most in the last minutes.
    var warnLeftMinutes: Int = 480
    /// The last hour: false the flame fights to stay lit, true the whole flame stays grey.
    var warnGrey: Bool = false
    /// Variants to compare. Each defaults to Claude's pick.
    /// How the warning's words show (none of them moves Today down): 0 a pill that takes the slot under the days
    /// now and then, 1 in the chip (tap it for more), 2 the small line above the title, 3 a bubble under the chip
    /// now and then.
    var warnLook: Int = 0
    /// The month ring: 0 plain, 1 with a glint running round it.
    var ringLook: Int = 1
    /// The streak going up: 0 glass (Today dims under frosted glass), 1 night (a dark sky with embers),
    /// 2 glass every day and night for milestones.
    var momentLook: Int = 2
    /// The lost sheet: 0 the flame goes out and relights on Start again, 1 calm, with the best streak kept lit.
    var lostLook: Int = 0
    /// The line under the streak going up: a mix (stats about friends, what you did, general lines, the odd quote),
    /// only about what you did yesterday (by what it counted as), or only general lines. A milestone always gets
    /// its own quote. `lineKind` is what yesterday's catch-up counted as, to try each kind.
    var lineMode: LineMode = .mix
    var lineKind: CatchUpKind = .meetUp

    /// How today shows that every bubble needs an answer: 0 time rings on some bubbles (before),
    /// 1 today's count in the strip plus a ring round today's pill, 2 today's count in the strip ("0/4").
    var dayProgress: Int = 2
    /// Today's friends as small faces in the line above the title, lit as you answer them.
    var showFaces: Bool = false
    /// Changing day by swiping: how far the finger must go, and how much the board follows it.
    var pageDistance: Double = 180
    var pageFollow: Double = 0.35
    /// How long a toast's Undo stays (a ring round the toast runs down over this time).
    var undoTime: Double = 6

    /// What every sheet is made of: 0 white, 1 the system's frosted glass, 2 soft blue.
    var sheetLook: Int = 1

    // Rendering
    var bubbleLook: Int = 0
    var showFPS: Bool = true
    var stressTen: Bool = false

    // Sound
    var sound: Bool = true
    var soundVolume: Double = 0.8
    var soundOnSilent: Bool = true

    /// The current values as plain text, for pasting back into the spec.
    var summary: String {
        Mirror(reflecting: self).children.compactMap { child -> String? in
            guard let label = child.label, label.hasPrefix("_"), !label.hasPrefix("_$") else { return nil }
            let name = String(label.dropFirst())
            switch child.value {
            case let d as Double: return "\(name) = \(String(format: "%.2f", d))"
            case let b as Bool: return "\(name) = \(b)"
            case let i as Int: return "\(name) = \(i)"
            default: return nil
            }
        }.joined(separator: "\n")
    }
}
