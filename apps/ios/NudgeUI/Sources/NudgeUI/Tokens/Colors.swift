import SwiftUI

/// Colours from the final screens' variables (nudge-v1-final.pen). Each has a light value from those designs and a dark
/// value from the Obsidian dark theme (nudge-dark-explorations.pen, "Dark 01 · Obsidian", picked 2026-12-05):
/// near-black, almost colourless, with berry as the one colour.
public enum NudgeColor {
    /// The page behind everything.
    public static let background = Color(light: 0xEAF1F9, dark: 0x0A0B0F)
    /// A slightly deeper page, for areas set back from the background.
    public static let backgroundDeep = Color(light: 0xDCE6F2, dark: 0x060709)
    /// The soft page under Friends, Coming up and Settings (spec "The app's frame", 2026-12-14): a cool off-white, not
    /// pure white, so the chrome's glass reads as glass; Obsidian's near-black in dark. Only Today has the sky.
    public static let softPage = Color(light: 0xF5F7FA, dark: 0x0A0B0F)
    /// A friend's name in the sky on their page, and the soft shadow that lifts it off the clouds.
    public static let skyName = Color(light: 0xFFFFFF, dark: 0xC5CFF0)
    public static let skyNameShadow = Color(light: 0x3F7CC4, lightAlpha: 0.4, dark: 0x0A1024, darkAlpha: 0.4)
    /// The faint wash of Today's sky over the top of the soft page (light only).
    public static let skyWash = Color(light: 0x9CC7F2, dark: 0x0A0B0F, darkAlpha: 0)
    /// A white card's edge on the soft page.
    public static let cardEdge = Color(light: 0x1C2742, lightAlpha: 0.06, dark: 0xFFFFFF, darkAlpha: 0.10)
    /// A white card's shadow on the soft page; none on Obsidian's black.
    public static let cardShadow = Color(light: 0x000000, lightAlpha: 0.035, dark: 0x000000, darkAlpha: 0)
    /// Over the page under a page grown from the action bar, as iOS dims under a sheet.
    public static let underPage = Color(light: 0x000000, lightAlpha: 0.12, dark: 0x000000, darkAlpha: 0.4)
    /// Cards, fields and solid buttons.
    public static let paper = Color(light: 0xFFFFFF, dark: 0x1B1D25)
    /// Main text.
    public static let ink = Color(light: 0x1C2742, dark: 0xFFFFFF)
    /// Secondary text.
    public static let inkSoft = Color(light: 0x5E6A85, dark: 0xAEB6C8)
    /// Quiet text and unselected icons.
    public static let quiet = Color(light: 0x9AA3B8, dark: 0x8D94A6)
    /// Hairlines between rows.
    public static let line = Color(light: 0xE3E7EE, dark: 0x25262C)
    /// Promises (their words, stamps and stars), and every action that does something for a friend (Did it, Promise,
    /// Show up now; decided 2026-12-13). In dark it's Obsidian's berry.
    public static let maroon = Color(light: 0xB3264F, dark: 0xFF5C8A)
    /// The fill behind white words or icons (the main button, count badges): a deeper berry in dark, so white on it
    /// stays readable.
    public static let maroonFill = Color(light: 0xB3264F, dark: 0xD63A68)
    /// Nudges: their stamps. Obsidian has no blue: nudges are a soft grey there and only promises get colour.
    public static let blue = Color(light: 0x3D6FC4, dark: 0xAEB6C8)
    /// Words on a nudge only (its eyebrow and line), in nudge blue a little darker to stay readable on glass. Labels,
    /// links and controls are `inkSoft`: blue means "this is a nudge" (decided 2026-12-07). In dark, the same soft
    /// grey as `blue`.
    public static let blueText = Color(light: 0x2F5FB3, dark: 0xAEB6C8)
    /// Show up now · Text's draft, drawn as the blue message bubble it becomes (the named exception to "blue is a
    /// nudge"). Obsidian has no blue for nudges, but a message is blue: a deeper one in dark, so white words stay readable.
    public static let draftBubble = Color(light: 0x3D6FC4, dark: 0x2F5FB3)
    /// A reminder's row in the tray: white at 60% on the tray's glass (frame "ReminderTray · open"); a faint lift in dark.
    public static let trayRow = Color(light: 0xFFFFFF, lightAlpha: 0.6, dark: 0xFFFFFF, darkAlpha: 0.06)
    /// A promise card's row whose wheel is open under it ("6 PM · Done ⌃"): a faint maroon wash.
    public static let openRow = Color(light: 0xA3304F, lightAlpha: 0.06, dark: 0xFF5C8A, darkAlpha: 0.10)
    /// A reminder's swipe, the motion prototype's colours (Tim, 2026-12-22: brighter than `sage` and `dangerFill`): the
    /// green the row fills with as it's swiped right to tick it, and the red uncovered as it's swiped left to delete it.
    public static let swipeDone = Color(red: 0.24, green: 0.68, blue: 0.42)
    public static let swipeDelete = Color(red: 0.88, green: 0.27, blue: 0.27)
    /// Done and kept.
    public static let sage = Color(light: 0x5E9A72, dark: 0x5CC98A)
    /// Words for something just done ("✓ You talked with Noah" on Anything to remember): a deeper green than `sage`,
    /// so small capitals stay readable on the sheet's glass (frame `Sheet/welcome-back · anything to remember`).
    public static let doneInk = Color(light: 0x1F7A55, dark: 0x5CC98A)
    /// Stars, birthdays and quests.
    public static let gold = Color(light: 0xE8B04A, dark: 0xE8B04A)
    /// The streak flame. Obsidian keeps one warm colour, so in dark the flame is gold.
    public static let coral = Color(light: 0xFF7A59, dark: 0xE8B04A)
    /// The words on a friend's Drifting tag (board "Friends · Who needs you"): a brown that stays readable on its pale
    /// wash, orange in dark.
    public static let drifting = Color(light: 0x94560A, dark: 0xF0A04B)
    /// The streak's warm glow as the streak goes up (frame `UpNext/check-in cleared · flame`): the flame's orange;
    /// gold in dark, like the flame there.
    public static let flameGlow = Color(light: 0xE8823A, dark: 0xE8B04A)
    /// Words for things that can't be undone ("Delete account" in Settings).
    public static let danger = Color(light: 0xC0392B, dark: 0xE5675A)
    /// The fill behind white words on a button that can't be undone: darker in dark mode so the words stay readable
    /// (4.6:1).
    public static let dangerFill = Color(light: 0xC0392B, dark: 0xC94A3D)
    /// The card for today in the day strip: navy in light; in dark a plum card, lighter at the top.
    public static let night = Color(light: 0x1C2742, dark: 0x5A1D33)
    /// The bottom of the today card (same as `night` in light).
    public static let nightDeep = Color(light: 0x1C2742, dark: 0x3A1221)
    /// The today card's edge (invisible in light).
    public static let nightRim = Color(light: 0x1C2742, dark: 0x7E364E)
    /// "done / total" on the today card.
    public static let nightCount = Color(light: 0xE8B04A, dark: 0xFF8FB0)

    /// Settings (on the plain page): a group's card, its edge and the lines between its rows.
    public static let settingsCard = Color(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.05)
    public static let settingsCardEdge = Color(light: 0x1C2742, lightAlpha: 0.08, dark: 0xFFFFFF, darkAlpha: 0.12)
    public static let settingsDivider = Color(light: 0x1C2742, lightAlpha: 0.07, dark: 0xFFFFFF, darkAlpha: 0.07)
    /// A choice row's track, and the chosen option on it.
    public static let choiceTrack = Color(light: 0xEEF1F6, dark: 0xFFFFFF, darkAlpha: 0.05)
    public static let choiceThumb = Color(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.14)
    public static let choiceThumbShadow = Color(light: 0x1C2742, lightAlpha: 0.12, dark: 0x000000, darkAlpha: 0)
    /// An answer you haven't picked in the morning check-in.
    public static let answer = Color(light: 0xEEF3FA, dark: 0xFFFFFF, darkAlpha: 0.10)
    /// A promise's Time of day (Tim's drawing, 2026-12-26): a choice, and the picked one under its maroon edge.
    public static let choice = Color(light: 0xF2F2F4, dark: 0xFFFFFF, darkAlpha: 0.08)
    public static let choiceWash = Color(light: 0xB3264F, lightAlpha: 0.08, dark: 0xFF5C8A, darkAlpha: 0.15)

    /// Friends: an empty pip (and a ghost's edge), a ghost's disc and the initials on it, and the search field.
    public static let pipEmpty = Color(light: 0x1C2742, lightAlpha: 0.12, dark: 0xFFFFFF, darkAlpha: 0.14)
    /// Pips at 1 or 2: coral, and berry in dark, where coral turns gold and would look like 3.
    public static let pipLow = Color(light: 0xFF7A59, dark: 0xFF5C8A)
    public static let ghost = Color(light: 0xDCE7F5, dark: 0x1B1D25)
    /// A tag under a note line (board "Notes/today · tags appear", 2026-12-20): its pill, and the dotted rim of the
    /// empty spot that adds one. The board has no dark frame; dark follows the field's lift.
    public static let noteTag = Color(light: 0xDFE6F2, dark: 0xFFFFFF, darkAlpha: 0.10)
    public static let noteTagSpot = Color(light: 0xB9C0CF, dark: 0x5A6175)
    /// Your messages' soft bubble in the chat (board "Exploring · chat that feels like an agent"); dark follows the
    /// field's lift.
    public static let yourBubble = Color(light: 0xE4ECF7, dark: 0xFFFFFF, darkAlpha: 0.10)
    /// The same on the chat's hazy glass, deeper so it stands off it (Tim, 2026-12-23).
    public static let yourBubbleOnGlass = Color(light: 0xC9DEF7, dark: 0xFFFFFF, darkAlpha: 0.14)
    public static let ghostInitials = Color(light: 0x4A5570, dark: 0xAEB6C8)
    public static let field = Color(light: 0xF1F3F7, dark: 0xFFFFFF, darkAlpha: 0.06)
    /// A person chip's edge (#1C27421A), also the hairline round a face with no photo.
    public static let chipEdge = Color(light: 0x1C2742, lightAlpha: 0.10, dark: 0xFFFFFF, darkAlpha: 0.12)
    /// The soft shadow under a face (board "Circle, medium, soft shadow", picked 2026-12-07) and under a pill.
    public static let softShadow = Color(light: 0x1C2742, lightAlpha: 0.25, dark: 0x000000, darkAlpha: 0.6)

    /// Hold and drop (spec F6, the motion prototype): an action pill, its ghost left behind while its words are up
    /// top, the ghost's dashed edge, and the pill's soft shadow.
    public static let dropPill = Color(light: 0xFFFFFF, lightAlpha: 0.9, dark: 0xFFFFFF, darkAlpha: 0.14)
    public static let dropGhost = Color(light: 0xFFFFFF, lightAlpha: 0.15, dark: 0xFFFFFF, darkAlpha: 0.05)
    public static let dropGhostEdge = Color(light: 0x5E6A85, lightAlpha: 0.6, dark: 0xAEB6C8, darkAlpha: 0.6)
    public static let dropShadow = Color(light: 0x000000, lightAlpha: 0.08, dark: 0x000000, darkAlpha: 0.3)
    /// The pip chip's soft shadow under the dark chip (frame `UpNext/check-in cleared · still`).
    public static let pipChipShadow = Color(light: 0x1C2742, lightAlpha: 0.12, dark: 0x000000, darkAlpha: 0.5)
    /// The "Let go" pill's glow: magenta's, or the dark pill's.
    public static let maroonGlow = Color(light: 0xB3264F, lightAlpha: 0.4, dark: 0x000000, darkAlpha: 0.5)
    public static let toastGlow = Color(light: 0x1C2742, lightAlpha: 0.4, dark: 0x000000, darkAlpha: 0.5)
    /// Words on a filled pill (magenta or dark): white in both modes.
    public static let onFill = Color(hex: 0xFFFFFF)
    /// A pill under the day strip (the toast): ink with white words and no edge, only its shadow (Tim, 2026-12-14: the
    /// white edge read as an outline, and Undo's ring already shows the time left); in dark a lifted grey with a hairline
    /// to stand off the dark sky.
    public static let toast = Color(light: 0x1C2742, dark: 0x2A2D38)
    public static let toastEdge = Color(light: 0xFFFFFF, lightAlpha: 0, dark: 0xFFFFFF, darkAlpha: 0.12)
    /// The words on a toast's white Undo, ink in both modes.
    public static let toastActionInk = Color(hex: 0x1C2742)
    /// Over the whole screen behind a `TabTip`.
    public static let tipDim = Color(light: 0x1C2742, lightAlpha: 0.4, dark: 0x000000, darkAlpha: 0.6)
    /// The gold "Kept your word" pill: its lighter end, its brown words and its warm shadow.
    public static let goldLight = Color(hex: 0xF7D774)
    public static let goldInk = Color(hex: 0x5A3B00)
    public static let goldShadow = Color(light: 0xB8860B, lightAlpha: 0.33, dark: 0x000000, darkAlpha: 0.6)
    /// The done moment's sparks and glow, with gold: white in both modes.
    public static let sparkle = Color(hex: 0xFFFFFF)

    /// A birthday on its own day (board "Exploring · F5 birthday nudge", decided 2026-12-12): the soap-bubble film's
    /// rim in dark.
    public static let birthdayRainbow: [Color] = [0xFF7AB6, 0xFFB86B, 0xFFE27A, 0x7FE0A8, 0x6FB6FF, 0xB48CFF, 0xFF7AB6]
        .map { Color(hex: $0) }
    /// The film in light, as the decided frame draws it: one soft wash over the whole bubble (pink at the bottom, then
    /// peach, mint, sky and violet round to pink again), not a bright ring at the rim (Tim, 2026-12-13: match the
    /// design). Dark keeps the rim of `birthdayRainbow`; the design has no dark frame.
    public static let birthdayFilm: [Color] = [
        (0xFF9AD5, 0.4), (0xFFD58A, 0.38), (0xB6F5A8, 0.38), (0x8AD8FF, 0.4), (0xB59BFF, 0.4), (0xFF9AD5, 0.4),
    ]
    .map { Color(hex: $0.0).opacity($0.1) }
    /// The film's violet glow inside its lower right edge, and its lavender shadow.
    public static let birthdayGlow = Color(hex: 0x9B7BF0).opacity(0.3)
    public static let birthdayShadow = Color(hex: 0x6A4FC0).opacity(0.2)
    /// The outline cake on its white stamp, in the decided frame's holographic gradient.
    public static let birthdayCake: [Color] = [0xFF5FB8, 0xFFB347, 0x5BE37A, 0x3CC8FF, 0x8E6BFF].map { Color(hex: $0) }

    /// Today's sky: top, middle (at 55%) and bottom of the page gradient.
    public static let sky = LinearGradient(
        stops: [
            .init(color: Color(light: 0x9CC8F2, dark: 0x15171F), location: 0),
            .init(color: Color(light: 0xD6E7F8, dark: 0x0A0B0F), location: 0.55),
            .init(color: Color(light: 0xFFFFFF, dark: 0x060709), location: 1),
        ],
        startPoint: .top, endPoint: .bottom)
}

extension Color {
    /// One colour for both modes.
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }

    /// A colour that follows light and dark mode, each with its own opacity.
    init(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) {
        self.init(
            uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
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

/// The flame's own full screens (board `CFrlT`): night while it's going out or out, and gold's fill once it's saved.
enum FlameScreenColor {
    static let night = [Color(hex: 0x04133A), Color(hex: 0x041942), Color(hex: 0x0B1A3C)]
}

/// The streak milestone screen's colours (boards `Moment/streak milestone · 1 · day 29`, `· 2`, `· 3 · gold`; the other
/// colours on the explore board's "streak milestones at 7, 100 and 365"). Night is the same for every colour.
enum MilestoneColor {
    static let night = [Color(hex: 0x2B3A66), Color(hex: 0x141C33), Color(hex: 0x0D1324)]
}

/// The first setup's story (specs/019-first-setup), at dawn whatever mode the phone is in.
public enum StoryColor {
    /// The light, which is also your stars.
    public static let gold = Color(hex: 0xFFD27A)
    public static let words = Color(hex: 0xFFFFFF)
    public static let wordsSoft = Color(hex: 0xFFFFFF).opacity(0.82)
    /// Behind words on the painting, so they stay readable.
    public static let wordsShadow = Color(hex: 0x080A20).opacity(0.55)
    /// Nudge's card and the main button, and the words on them.
    public static let card = Color(hex: 0xFFFFFF)
    public static let ink = Color(hex: 0x1C2742)
    /// What you said, while Nudge thinks.
    public static let yours = Color(hex: 0x8F7CE6)
    public static let yoursInk = Color(hex: 0x14102E)
    /// The light filling the screen as you reach Earth.
    public static let bloom = RadialGradient(
        colors: [Color(hex: 0xFFF3D6), Color(hex: 0xFFD9A0), Color(hex: 0xFFD9A0).opacity(0)], center: .center,
        startRadius: 0, endRadius: 100)
    static let glass = Color(hex: 0xFFFFFF).opacity(0.12)
    /// Bright where the light catches it, top left and bottom right.
    static let glassEdge = LinearGradient(
        colors: [0.85, 0.22, 0.18, 0.55].map { Color(hex: 0xFFFFFF).opacity($0) }, startPoint: .topLeading,
        endPoint: .bottomTrailing)
    static let night = Color(hex: 0x0C0E28)
    static let form = Color(hex: 0x0E102C).opacity(0.44)
    static let soap: [Color] = [
        Color(hex: 0x96E1FF).opacity(0.26), Color(hex: 0xFFD696).opacity(0.2), Color(hex: 0xFFAAE1).opacity(0.24),
        Color(hex: 0xAAA0FF).opacity(0.26), Color(hex: 0x96F0DC).opacity(0.22), Color(hex: 0x96E1FF).opacity(0.26),
    ]
}

extension StreakFlame.Tier {
    /// The colour's sparks: the embers round the flame it grows out of, and the swirl as it changes.
    var spark: Color {
        switch self {
        case .starter, .orange: Color(hex: 0xFF9A4A)
        case .gold: Color(hex: 0xFFD36B)
        case .blue: Color(hex: 0x7CC0FF)
        case .violet: Color(hex: 0xB48CFF)
        }
    }

    /// The screen it fills once it has changed, top to bottom.
    var fill: [Color] {
        switch self {
        case .starter, .orange: [Color(hex: 0xFFE9D9), Color(hex: 0xFFB27A), Color(hex: 0xF2702E)]
        case .gold: [Color(hex: 0xFFF4D1), Color(hex: 0xFFD86E), Color(hex: 0xF5A93A)]
        case .blue: [Color(hex: 0xE6F2FF), Color(hex: 0x93C7FF), Color(hex: 0x3E80E0)]
        case .violet: [Color(hex: 0xF2E8FF), Color(hex: 0xC7A6FF), Color(hex: 0x7A4FE0)]
        }
    }

    /// The words on that screen.
    var words: Color {
        switch self {
        case .starter, .orange: Color(hex: 0x3A1405)
        case .gold: Color(hex: 0x3B1D0A)
        case .blue: Color(hex: 0x0B2447)
        case .violet: Color(hex: 0x2A0F4D)
        }
    }

    var name: String {
        switch self {
        case .starter: "small"
        case .orange: "orange"
        case .gold: "gold"
        case .blue: "blue"
        case .violet: "violet"
        }
    }
}
