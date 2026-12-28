import SwiftUI

/// The streak and the stars at the top of Today, in one glass pill like the menu button across from them (Tim,
/// 2026-12-23). The flame's half opens the streak and stars page on the flame, the star's half on the stars; to VoiceOver
/// it's one button. With no streak only the stars are in it.
public struct StreakPill: View {
    let streak: Int
    let stars: Int
    var week: (stars: Int, limit: Int)?
    let starsLanded: Date?
    let glow: Bool
    let flame: FlameState?
    let daysLate: Int
    let action: (StreakStarsSide) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - week: the week's stars and its limit, shown in place of the total ("770 / 800") when it isn't nil (main spec
    ///     F7: within 100 of the limit); the screen decides when.
    ///   - starsLanded: when stars last landed on the star, so it glows brighter for a moment.
    ///   - glow: the flame and its number glow warm while the streak goes up (frame `UpNext/check-in cleared · flame`).
    ///     The screen animates it on and off, and the number rolls up as `streak` changes.
    ///   - flame: how the flame is doing (spec 008). Paused, it burns lower and its number fades; out, it stays, grey
    ///     over a 0. Nil is the streak before those rules: no flame at 0.
    ///   - daysLate: how many days it has been paused, 1 or 2. Read only while `flame` is paused.
    ///   - action: the side that was tapped.
    public init(
        streak: Int, stars: Int, week: (stars: Int, limit: Int)? = nil, starsLanded: Date? = nil, glow: Bool = false,
        flame: FlameState? = nil, daysLate: Int = 1, action: @escaping (StreakStarsSide) -> Void = { _ in }
    ) {
        self.streak = streak
        self.stars = stars
        self.week = week
        self.starsLanded = starsLanded
        self.glow = glow
        self.flame = flame
        self.daysLate = flame == .paused ? daysLate : 0
        self.action = action
    }

    public var body: some View {
        HStack(spacing: 0) {
            if flameShown {
                half(.streak) {
                    count("\(streak)", quiet: flame == .out, fade: LateFlame(daysLate: Double(daysLate)).number) {
                        StreakFlame(days: streak, daysLate: daysLate, grey: flame == .out)
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: daysLate)
                    .background { if glow { flameGlow } }
                    .padding(.leading, NudgeCount.chipSide).padding(.trailing, NudgeCount.pillGap / 2)
                }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
            half(.stars) {
                count(StarCount.shown(week?.stars ?? stars), after: week.map { " / \($0.limit)" }) {
                    GlowingStar(boostedAt: starsLanded).anchorPreference(key: StarAnchor.self, value: .bounds) { $0 }
                }
                .padding(.leading, flameShown ? NudgeCount.pillGap / 2 : NudgeCount.chipSide)
                .padding(.trailing, NudgeCount.chipSide)
            }
        }
        // The first day of a streak brings the flame in beside the stars, which stay where they are.
        .animation(reduceMotion ? .easeOut(duration: 0.2) : NudgeMotion.pillIn, value: flameShown)
        // Its own width: a short row squeezed the numbers (Tim, 2026-12-13).
        .fixedSize()
        .nudgeChromeGlass(in: Capsule(), onSoftPage: false)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action(flameShown ? .streak : .stars) }
        .accessibilityLabel(label)
        .accessibilityHint("Opens your streak and stars")
        .accessibilityIdentifier("streak-pill")
    }

    /// One half of the pill, as tall as the pill, so all of it can be tapped.
    private func half(_ side: StreakStarsSide, @ViewBuilder _ content: () -> some View) -> some View {
        Button {
            action(side)
        } label: {
            content().frame(minHeight: NudgeChrome.menuSide).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var flameShown: Bool { streak > 0 || flame == .out }

    /// A picture and its number, which rolls to its new value, then quieter words after it.
    private func count(
        _ number: String, after: String? = nil, quiet: Bool = false, fade: Double = 1, @ViewBuilder art: () -> some View
    ) -> some View {
        HStack(spacing: NudgeCount.chipGap) {
            art()
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(number).font(NudgeFont.chip).foregroundStyle(quiet ? NudgeColor.inkSoft : NudgeColor.ink)
                    .contentTransition(.numericText()).opacity(fade)
                if let after { Text(after).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft) }
            }
            .lineLimit(1)
        }
    }

    private var flameGlow: some View {
        Capsule().fill(NudgeColor.flameGlow.opacity(0.15))
            .overlay(Capsule().strokeBorder(NudgeColor.flameGlow.opacity(0.8), lineWidth: 1.5))
            .shadow(color: NudgeColor.flameGlow.opacity(0.6), radius: 9)
            .padding(.horizontal, -NudgeCount.glowSide).padding(.vertical, -NudgeCount.glowAbove)
            .transition(.opacity)
    }

    /// Both numbers in full, whatever the pill shortens; no streak at 0.
    private var label: String {
        let stars = week.map { "\($0.stars) of \($0.limit) stars this week" } ?? "\(stars) stars"
        if let flame, flameShown { return "\(flame.spoken(days: streak)), \(stars)" }
        return streak > 0 ? "\(streak) day streak, \(stars)" : stars
    }
}

/// Where the pill's star is, so a screen can send stars flying onto it (the done moment). Changes nothing about how the
/// pill looks.
public struct StarAnchor: PreferenceKey {
    public static var defaultValue: Anchor<CGRect>? { nil }
    public static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

#Preview("The streak and stars, every state") {
    StreakPillStates().padding().nudgeSky()
}

#Preview("The streak and stars, dark") {
    StreakPillStates().padding().nudgeSky().preferredColorScheme(.dark)
}

/// Every state of the pill: no streak, each flame, the week near its limit, "12.4k", and glowing as the streak goes up.
public struct StreakPillStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .trailing, spacing: NudgeSpace.m) {
            StreakPill(streak: 0, stars: 45)
            StreakPill(streak: 1, stars: 45)
            StreakPill(streak: 41, stars: 45)
            StreakPill(streak: 100, stars: 770, week: (770, 800))
            StreakPill(streak: 365, stars: 12_400)
            StreakPill(streak: 42, stars: 45, glow: true)
        }
    }
}
