import SwiftUI

/// A side of the streak and stars page: the tile that's picked, and what shows under the tiles.
public enum StreakStarsSide: Sendable {
    case streak, stars
}

/// The streak and stars page (specs/008-stars-streak, item 6; Tim, 2026-12-23: "the stars are not obvious at all"): two
/// equal tiles, the flame with "41 day streak" and the star with "12.4k stars", and under them what's behind the picked
/// one. Only the picked one's art moves. Both sides are always laid out, one of them unseen, so the page is as tall as the taller one and a tap on a
/// tile moves nothing. The screen gives the numbers and the two sides.
public struct StreakStarsPage<StreakSide: View, StarsSide: View>: View {
    let streak: Int
    let stars: Int
    let flame: FlameState?
    let outSince: String?
    let daysLate: Int
    let streakSide: StreakSide
    let starsSide: StarsSide
    @State private var side: StreakStarsSide
    @State private var cardRoom: CGFloat = 0

    /// - Parameters:
    ///   - flame: how the flame is doing (spec 008): "22 day flame", or lower and paler over "22 days, paused". Nil is
    ///     the streak before those rules ("41 day streak").
    ///   - daysLate: how many days it has been paused, 1 or 2. Read only while `flame` is paused.
    ///   - outSince: the day a flame that's out went out ("Tue, Dec 22"): the tile says "Out" over "since Tue, Dec 22".
    ///   - opensOn: the tile that's picked when the page opens.
    public init(
        streak: Int, stars: Int, flame: FlameState? = nil, daysLate: Int = 1, outSince: String? = nil,
        opensOn: StreakStarsSide = .streak, @ViewBuilder streakSide: () -> StreakSide,
        @ViewBuilder starsSide: () -> StarsSide
    ) {
        self.streak = streak
        self.stars = stars
        self.flame = flame
        self.daysLate = flame == .paused ? daysLate : 0
        self.outSince = flame == .out ? outSince : nil
        self.streakSide = streakSide()
        self.starsSide = starsSide()
        _side = State(initialValue: opensOn)
    }

    public var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                CountTile(
                    outSince == nil ? "\(streak)" : "Out", words,
                    spoken: flame?.spoken(days: streak, outSince: outSince) ?? "\(streak) day streak",
                    picked: side == .streak, captionShrinks: outSince != nil
                ) {
                    side = .streak
                } art: {
                    BreathingFlame(
                        days: streak, size: 58, daysLate: daysLate, grey: flame == .out, moves: side == .streak)
                }
                CountTile(StarCount.shown(stars), "stars", spoken: "\(stars) stars", picked: side == .stars) {
                    side = .stars
                } art: {
                    TiltingStar(size: 58, moves: side == .stars)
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
        case nil: "day streak"
        case .paused: streak == 1 ? "day, paused" : "days, paused"
        // The day stays in one piece, never "since Tue," over "Dec 22".
        case .out: outSince.map { "since \($0.replacing(" ", with: "\u{00A0}"))" } ?? "day flame"
        case .going: "day flame"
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
    let captionShrinks: Bool
    let action: () -> Void
    let art: Art

    /// - Parameters:
    ///   - spoken: what VoiceOver says ("41 day streak").
    ///   - captionShrinks: for a date under the number, which shrinks on a narrow phone at large text and never splits
    ///     mid-word.
    init(
        _ number: String, _ caption: String, spoken: String, picked: Bool, captionShrinks: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder art: () -> Art
    ) {
        self.number = number
        self.caption = caption
        self.spoken = spoken
        self.picked = picked
        self.captionShrinks = captionShrinks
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
                    .multilineTextAlignment(captionShrinks ? .center : .leading)
                    .lineLimit(captionShrinks ? 2 : nil).minimumScaleFactor(captionShrinks ? 0.6 : 1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 152, maxHeight: .infinity)
            .choiceGlass(picked: picked, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(picked ? .isSelected : [])
        // Past this size "day streak" no longer fits half the phone.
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
