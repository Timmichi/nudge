import SwiftUI

/// A side of the streak and stars page: the tile that's picked, and what shows under the tiles.
public enum StreakStarsSide: Sendable {
    case streak, stars
}

/// The streak and stars page (specs/008-stars-streak, item 6; Tim, 2026-12-23: "the stars are not obvious at all"): two
/// equal tiles, the flame with "41 day flame" and the star with "12.4k stars", and under them what's behind the picked
/// one. Both sides are always laid out, one of them unseen, so the page is as tall as the taller one and a tap on a
/// tile moves nothing. The screen gives the numbers and the two sides.
public struct StreakStarsPage<StreakSide: View, StarsSide: View>: View {
    let streak: Int
    let stars: Int
    let flame: FlameState?
    let outSince: String?
    let streakSide: StreakSide
    let starsSide: StarsSide
    @State private var side: StreakStarsSide
    @State private var cardRoom: CGFloat = 0

    /// - Parameters:
    ///   - flame: how the flame is doing (spec 008): "22 day flame", or grey over "22 days, paused". Nil from a
    ///     server before those rules.
    ///   - outSince: the day a flame that's out went out ("Tue, Dec 22"), said under its 0.
    ///   - opensOn: the tile that's picked when the page opens.
    public init(
        streak: Int, stars: Int, flame: FlameState? = nil, outSince: String? = nil,
        opensOn: StreakStarsSide = .streak, @ViewBuilder streakSide: () -> StreakSide,
        @ViewBuilder starsSide: () -> StarsSide
    ) {
        self.streak = streak
        self.stars = stars
        self.flame = flame
        self.outSince = outSince
        self.streakSide = streakSide()
        self.starsSide = starsSide()
        _side = State(initialValue: opensOn)
    }

    public var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                CountTile(
                    "\(streak)", words,
                    spoken: (flame ?? .going).spoken(days: streak, outSince: outSince), picked: side == .streak
                ) {
                    side = .streak
                } art: {
                    StreakFlame(days: streak, size: 58, grey: flame == .paused || flame == .out)
                }
                CountTile(StarCount.shown(stars), "stars", spoken: "\(stars) stars", picked: side == .stars) {
                    side = .stars
                } art: {
                    RainbowStar(size: 58, relativeTo: .callout)
                }
            }
            // Both as tall as the taller one.
            .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .top) {
                shown(on: .streak) { VStack(spacing: NudgeSpace.m) { streakSide } }
                    .onPreferenceChange(OpenCardRoom.self) { cardRoom = $0 }
                // A missed day's open card makes the page taller. That room stays empty under the stars, or their rows
                // would spread to fill it.
                shown(on: .stars) { VStack(spacing: NudgeSpace.l) { starsSide }.padding(.bottom, cardRoom) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .animation(NudgeMotion.settle, value: side)
    }

    /// The words under the flame's number.
    private var words: String {
        switch flame {
        case .paused: streak == 1 ? "day, paused" : "days, paused"
        // The day stays in one piece on its own line, never "Out since Tue," over "Dec 22".
        case .out: outSince.map { "Out since \($0.replacing(" ", with: "\u{00A0}"))" } ?? "day flame"
        case .going, nil: "day flame"
        }
    }

    /// One side, clear while the other shows, so nobody sees it and VoiceOver skips it; the two never show together on
    /// the way.
    private func shown(on own: StreakStarsSide, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .modifier(SecondHalfFade(shown: side == own ? 1 : 0))
            .allowsHitTesting(side == own)
    }
}

/// A big number with its art over it and what it counts under it: one button, navy (plum in dark) when it's the one
/// you're looking at.
private struct CountTile<Art: View>: View {
    let number: String
    let caption: String
    let spoken: String
    let picked: Bool
    let action: () -> Void
    let art: Art

    /// - Parameter spoken: what VoiceOver says ("41 day flame").
    init(
        _ number: String, _ caption: String, spoken: String, picked: Bool, action: @escaping () -> Void,
        @ViewBuilder art: () -> Art
    ) {
        self.number = number
        self.caption = caption
        self.spoken = spoken
        self.picked = picked
        self.action = action
        self.art = art()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        Button(action: action) {
            VStack(spacing: 3) {
                art
                Text(number).font(NudgeFont.display(36, relativeTo: .largeTitle))
                    .foregroundStyle(picked ? Color.white : NudgeColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(caption).font(NudgeFont.body(14, .semibold, relativeTo: .subheadline))
                    .foregroundStyle(picked ? Color.white.opacity(0.72) : NudgeColor.inkSoft)
                    // On a narrow phone at large text the date under "Out since" shrinks, never splits mid-word.
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 152, maxHeight: .infinity)
            .choiceGlass(picked: picked, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(picked ? .isSelected : [])
        // Past this size "days, paused" no longer fits half the phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

#Preview("Streak and stars") {
    ScrollView { StreakSheetStates(.streak).padding(NudgeSpace.xxl) }.background(NudgeColor.sky)
}

#Preview("Stars picked, dark") {
    ScrollView { StreakSheetStates(.stars).padding(NudgeSpace.xxl) }.background(NudgeColor.sky)
        .preferredColorScheme(.dark)
}

#Preview("No streak") {
    StreakSheetStates(.noStreak).padding(NudgeSpace.xxl).background(NudgeColor.sky)
}
