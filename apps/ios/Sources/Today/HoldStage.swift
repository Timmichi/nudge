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

    /// The top line's middle: across the middle of the stage, whatever the board's scale.
    static func banner(in stage: CGSize) -> CGPoint { CGPoint(x: stage.width / 2, y: NudgeMotion.Hold.bannerTop) }

    /// An action pill's lane: its middle, how wide it is, and where the pill sits in it. Done and commitments end
    /// `pillEdge` in from the right edge; setting aside is tucked against the left edge.
    static func pill(_ action: HoldAction, in stage: CGSize) -> (centre: CGPoint, width: CGFloat, alignment: Alignment)
    {
        let y = action.spot.y * stage.height
        switch action.role {
        case .aside: return (CGPoint(x: stage.width / 2, y: y), stage.width, .leading)
        case .done, .commit:
            let lane = NudgeMotion.Hold.rightPillLane
            return (CGPoint(x: stage.width - NudgeMotion.Hold.pillEdge - lane / 2, y: y), lane, .trailing)
        }
    }

    /// The friend's photo: its middle and diameter.
    static func friend(in stage: CGSize) -> (centre: CGPoint, size: CGFloat) {
        let size = min(stage.width * NudgeMotion.Hold.friendWidth, stage.height * NudgeMotion.Hold.friendMaxHeight)
        let centre = NudgeMotion.Hold.friendCentre
        return (CGPoint(x: stage.width * centre.x, y: stage.height * centre.y), size)
    }

    /// The friend's name, at the left: its left edge, its middle's height, and how wide it may be, so it ends before
    /// the photo.
    static func name(in stage: CGSize) -> (leading: CGFloat, y: CGFloat, width: CGFloat) {
        let photo = friend(in: stage)
        let leading = NudgeSpace.page
        let width = max(0, photo.centre.x - photo.size / 2 - NudgeMotion.Hold.pillEdge - leading)
        return (leading, stage.height * NudgeMotion.Hold.nameHeight, width)
    }
}

/// What shows while a bubble is held (spec F6, the motion prototype's layout): the actions as pills around the friend,
/// and the top reading "Drag onto an action". Over an action, its words move up to the top ("Let go: did it") and its
/// pill stays behind as a faint ghost; the others dim.
struct HoldStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let actions: [HoldAction]
    /// The live action the bubble is over, if any.
    let over: HoldAction?
    let stage: CGSize

    var body: some View {
        ZStack {
            ForEach(actions, id: \.self) { action in
                let place = HoldLayout.pill(action, in: stage)
                Chip(systemImage: action.systemImage, text: action.title, label: action.title)
                    .opacity(
                        over == nil
                            ? 1 : (over == action ? NudgeMotion.Hold.ghostOpacity : NudgeMotion.Hold.dimOpacity)
                    )
                    .frame(width: place.width, alignment: place.alignment)
                    .position(place.centre)
            }
            top.position(HoldLayout.banner(in: stage))
        }
        .frame(width: stage.width, height: stage.height)
        // With Reduce Motion the words fade in place rather than spring up.
        .animation(reduceMotion ? NudgeMotion.Hold.stageFade : NudgeMotion.Hold.hoverSpring, value: over)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var top: some View {
        if let over {
            Toast(over.letGo, systemImage: over.systemImage, style: over.letGoStyle).id(over)
                .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                .padding(.horizontal, NudgeSpace.l)
        } else {
            // Plain words with a drag icon, not a pill, so it never looks like one of the actions (decision log
            // 2026-11-27).
            Label("Drag onto an action", systemImage: "hand.draw").font(NudgeFont.label)
                .foregroundStyle(NudgeColor.inkSoft)
        }
    }
}

/// The friend a held bubble is for, standing behind the bubbles (spec F6): their photo circle until avatars (F10), with
/// their name large at the left, as in the motion prototype. None for a promise to yourself.
struct HoldFriend: View {
    let bubble: Bubble
    let stage: CGSize

    var body: some View {
        if let friend = bubble.people.first {
            let photo = HoldLayout.friend(in: stage)
            let name = HoldLayout.name(in: stage)
            ZStack {
                PersonPhoto(name: friend.name, photo: friend.photo, size: photo.size).position(photo.centre)
                Text(friend.shortName ?? friend.name)
                    .font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .lineLimit(2).minimumScaleFactor(0.6)
                    .frame(width: name.width, alignment: .leading)
                    .position(x: name.leading + name.width / 2, y: name.y)
            }
            .frame(width: stage.width, height: stage.height)
            .transition(.opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
