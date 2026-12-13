import NudgeUI
import SwiftUI
import UIKit

/// What shows while a bubble is held (spec F6): the friend large and still behind the bubbles, the actions as pills
/// around them, and the top reading "Drag onto an action". Over an action, its words move up to the top ("Let go: did
/// it") and its pill stays behind as a faint ghost; the others dim. Drawn over the board, in the board's own points
/// times `scale`.
struct HoldStage: View {
    let bubble: Bubble
    let actions: [HoldAction]
    /// The live action the bubble is over, if any.
    let over: HoldAction?
    let board: CGSize
    let scale: CGFloat

    var body: some View {
        let size = CGSize(width: board.width * scale, height: board.height * scale)
        ZStack {
            ForEach(actions, id: \.self) { action in
                Chip(systemImage: action.systemImage, text: action.title, label: action.title)
                    .opacity(
                        over == nil
                            ? 1 : (over == action ? NudgeMotion.Hold.ghostOpacity : NudgeMotion.Hold.dimOpacity)
                    )
                    .padding(.horizontal, NudgeSpace.page)
                    .frame(width: size.width, alignment: action.role == .done ? .trailing : .leading)
                    .position(x: size.width / 2, y: action.spot.y * size.height)
            }
            top.position(x: size.width / 2, y: NudgeSpace.xl)
        }
        .frame(width: size.width, height: size.height)
        .animation(NudgeMotion.Hold.hoverSpring, value: over)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var top: some View {
        if let over {
            Toast(over.letGo, systemImage: over.systemImage).id(over).transition(.scale.combined(with: .opacity))
        } else {
            // Plain words with a drag icon, not a pill, so it never looks like one of the actions (decision log
            // 2026-11-27).
            Label("Drag onto an action", systemImage: "hand.draw").font(NudgeFont.label)
                .foregroundStyle(NudgeColor.inkSoft)
        }
    }
}

/// The friend a held bubble is for, large and still behind the bubbles (spec F6): their photo circle until avatars
/// (F10). None for a promise to yourself.
struct HoldFriend: View {
    let bubble: Bubble
    let board: CGSize
    let scale: CGFloat

    var body: some View {
        if let friend = bubble.people.first {
            PersonPhoto(name: friend.name, photo: friend.photo, size: NudgeMotion.Hold.friendSize * scale)
                .position(x: board.width / 2 * scale, y: board.height * NudgeMotion.Hold.friendHeight * scale)
                .transition(.opacity)
                .allowsHitTesting(false)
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

    /// Dropped: done plays the system success haptic (spec F3); setting aside one soft tap.
    static func dropped(on action: HoldAction) {
        switch action.role {
        case .done: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .aside:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: NudgeMotion.Hold.setAsideHaptic)
        }
    }
}
