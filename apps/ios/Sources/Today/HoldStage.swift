import NudgeUI
import SwiftUI
import UIKit

/// Where the hold stage puts everything (spec F6, the motion prototype's layout), in points of the stage: the space
/// from the board's top down to the tab bar, with the reminders tray and action bar hidden.
enum HoldLayout {
    /// How far in from the left the board starts: across the middle of the space when the board, scaled to fit, is
    /// narrower than it (a short phone, or larger text, scales it to the height).
    static func boardInset(area: CGSize, board: CGSize, scale: CGFloat) -> CGFloat {
        max(0, (area.width - board.width * scale) / 2)
    }

    /// The stage on screen: the space's whole width, from `stageTop` under the board's top down to the tab bar
    /// (`below`: the hidden tray and action bar, and the gap above the tab bar).
    static func stage(area: CGSize, below: CGFloat) -> CGSize {
        CGSize(width: area.width, height: area.height + below - NudgeMotion.Hold.stageTop)
    }

    /// An action pill's lane: its middle, how wide it is, and where the pill sits in it. Done and commitments end
    /// `pillEdge` in from the right edge; setting aside is tucked against the left edge.
    static func pill(_ action: HoldAction, in stage: CGSize) -> (centre: CGPoint, width: CGFloat, alignment: Alignment)
    {
        let y = action.spot.y * stage.height
        switch action.role {
        case .aside: return (CGPoint(x: stage.width / 2, y: y), stage.width, .leading)
        case .done, .commit:
            // The lane spans the stage but for the margins, so a pill with large text grows left before it wraps.
            let lane = stage.width - 2 * NudgeMotion.Hold.pillEdge
            return (CGPoint(x: stage.width / 2, y: y), lane, .trailing)
        }
    }

    /// The friend's photo: its middle, across the middle of the screen, and its diameter.
    static func friend(in stage: CGSize) -> (centre: CGPoint, size: CGFloat) {
        let size = min(stage.width * NudgeMotion.Hold.friendWidth, stage.height * NudgeMotion.Hold.friendMaxHeight)
        let centre = NudgeMotion.Hold.friendCentre
        return (CGPoint(x: stage.width * centre.x, y: stage.height * centre.y), size)
    }
}

/// What shows while a bubble is held (spec F6, the motion prototype's look): the actions as white pills around the
/// friend. Over an action its own pill stays behind as a dashed ghost and the others dim; its words go up to the top of
/// the board, just under the day strip (`LetGoBanner`, drawn by Today).
struct HoldStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let actions: [HoldAction]
    /// The live action the bubble is over, if any.
    let over: HoldAction?
    let stage: CGSize
    /// Where each pill is drawn on the stage: the finger is over an action only inside its pill (`HoldAction.over`).
    var onPill: (HoldAction, CGRect) -> Void = { _, _ in }

    private static let space = "holdStage"

    var body: some View {
        ZStack {
            ForEach(actions, id: \.self) { action in
                let place = HoldLayout.pill(action, in: stage)
                DropPill(action: action, ghost: over == action)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(Self.space))
                    } action: {
                        onPill(action, $0)
                    }
                    .opacity(over == nil || over == action ? 1 : NudgeMotion.Hold.dimOpacity)
                    .frame(width: place.width, alignment: place.alignment)
                    .position(place.centre)
            }
        }
        .frame(width: stage.width, height: stage.height)
        .coordinateSpace(.named(Self.space))
        .animation(reduceMotion ? NudgeMotion.Hold.stageFade : NudgeMotion.Hold.hoverSpring, value: over)
        .allowsHitTesting(false)
    }
}

/// An action to drop on: a white pill with its icon, as in the motion prototype. Setting aside is tucked against the
/// left edge, square on that side. While its words are up top it's a faint dashed ghost.
private struct DropPill: View {
    let action: HoldAction
    let ghost: Bool

    var body: some View {
        let round = NudgeMotion.Hold.pillHeight / 2
        let tucked = action.role == .aside
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: tucked ? 0 : round, bottomLeadingRadius: tucked ? 0 : round,
            bottomTrailingRadius: round, topTrailingRadius: round)
        HStack(spacing: NudgeSpace.xs) {
            Image(systemName: action.systemImage).font(NudgeFont.pillDetail)
            Text(action.title).font(NudgeFont.button)
        }
        .foregroundStyle(NudgeColor.inkSoft)
        .padding(.horizontal, NudgeSpace.m)
        .frame(minHeight: NudgeMotion.Hold.pillHeight)
        .background(shape.fill(ghost ? NudgeColor.dropGhost : NudgeColor.dropPill))
        .overlay(
            shape.stroke(
                ghost ? NudgeColor.dropGhostEdge : .clear,
                style: StrokeStyle(lineWidth: NudgeMotion.Hold.ghostEdge, dash: NudgeMotion.Hold.ghostDash))
        )
        .opacity(ghost ? NudgeMotion.Hold.ghostOpacity : 1)
        .shadow(
            color: ghost ? .clear : NudgeColor.dropShadow, radius: NudgeMotion.Hold.pillShadow.width,
            y: NudgeMotion.Hold.pillShadow.height)
    }
}

/// The top line while holding, centred just under the day strip (Tim, 2026-12-13): "Drag onto an action" in plain words
/// with a drag icon (not a pill, so it never looks like one of the actions, decision log 2026-11-27), or the action
/// itself, "Let go: …", in magenta, or dark for setting aside (spec F6). With Reduce Motion the words fade in place
/// rather than grow.
struct LetGoBanner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let over: HoldAction?

    var body: some View {
        Group {
            if let over {
                let maroon = over.letGoStyle == .maroon
                HStack(spacing: NudgeSpace.xs) {
                    Image(systemName: over.systemImage).font(NudgeFont.pill)
                    Text(over.letGo).font(NudgeFont.textStrong)
                }
                .foregroundStyle(NudgeColor.onFill)
                // Its words never cut short: "· counts as broken" has to show, so a long line wraps, as many lines as
                // it takes.
                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.xs)
                .frame(minHeight: NudgeMotion.Hold.bannerHeight)
                .background(Capsule().fill(maroon ? NudgeColor.maroonFill : NudgeColor.toast))
                .shadow(
                    color: maroon ? NudgeColor.maroonGlow : NudgeColor.toastGlow,
                    radius: NudgeMotion.Hold.bannerGlow.width, y: NudgeMotion.Hold.bannerGlow.height
                )
                .id(over)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale(scale: NudgeMotion.Hold.bannerFrom, anchor: .bottom).combined(with: .opacity))
            } else {
                HStack(spacing: NudgeSpace.xs) {
                    Image(systemName: "hand.draw")
                    Text("Drag onto an action")
                }
                .font(NudgeFont.label).foregroundStyle(NudgeColor.inkSoft)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, NudgeSpace.l)
    }
}

/// The friend a held bubble is for, standing behind the bubbles (spec F6): their photo circle until avatars (F10), in
/// the middle of the screen, without their name (Tim, 2026-12-13). None for a promise to yourself.
struct HoldFriend: View {
    let bubble: Bubble
    /// The friend's pips, for the pips and word under their photo; nil while Friends hasn't loaded (just the photo).
    let pips: Int?
    let stage: CGSize

    var body: some View {
        if let friend = bubble.people.first {
            let photo = HoldLayout.friend(in: stage)
            ZStack {
                PersonPhoto(name: friend.name, photo: friend.photo, size: photo.size).position(photo.centre)
                // Centred under the photo, hung from its bottom so the photo stays put whether or not the pips have
                // loaded. The pips carry the colour; the word is in ink soft, to stay readable on the pale sky.
                if let pips {
                    VStack(spacing: NudgeSpace.xs) {
                        Pips(pips)
                        Text(Standing.word(pips)).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                    }
                    .fixedSize()
                    .frame(width: stage.width, height: 0, alignment: .top)
                    .position(x: photo.centre.x, y: photo.centre.y + photo.size / 2 + NudgeSpace.s)
                }
            }
            .frame(width: stage.width, height: stage.height)
            .transition(.opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// How keeping up with a friend is going, in a word, from their pips (spec F7: 5 Close, 4 Warm, 3 Steady, 2 Needs
/// care, 1 Drifting).
enum Standing {
    static func word(_ pips: Int) -> String {
        switch pips {
        case 5...: "Close"
        case 4: "Warm"
        case 3: "Steady"
        case 2: "Needs care"
        default: "Drifting"
        }
    }
}

/// The haptics of holding and dropping (spec F6), at `NudgeMotion.Hold`'s strengths. Silent where the phone has none.
@MainActor enum HoldHaptics {
    static func lift() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: NudgeMotion.Hold.liftHaptic)
    }
    static func over() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: NudgeMotion.Hold.overHaptic)
    }
    static func off() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: NudgeMotion.Hold.offHaptic) }

    /// Dropped: setting aside plays one soft tap; done plays the done moment's own (`DoneEffects`), and a commitment
    /// opens its sheet.
    static func dropped(on action: HoldAction) {
        switch action.role {
        case .done, .commit: break
        case .aside:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: NudgeMotion.Hold.setAsideHaptic)
        }
    }
}
