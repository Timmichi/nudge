import NudgeUI
import SwiftUI

/// The first setup, one screen at a time (specs/019-first-setup).
struct SetupView: View {
    let flow: SetupFlow
    /// Nil in the -setup sample.
    var session: SessionStore?
    /// "I already have an account"; nil in practice, where you're signed in.
    var onAccount: (() -> Void)?
    /// On to Today.
    let onEnd: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch flow.step {
            case .opening:
                SetupOpening(
                    from: flow.sawOpening ? .yourself : .hello, onAccount: onAccount,
                    onDone: flow.next)
            case .friend: SetupPickFriend(flow: flow)
            case .closeness: SetupCloseness(flow: flow)
            case .news: SetupWhatsNew(flow: flow)
            case .bubble: SetupBubble(flow: flow)
            case .signIn: SetupSignIn(flow: flow, session: session, onSkip: onEnd)
            case .flame: SetupFlame(flow: flow)
            case .plan:
                if flow.practice {
                    SetupPlanPractice(flow: flow)
                } else if let friend = flow.saved, let api = flow.api {
                    SetupPlan(flow: flow, friend: friend, api: api)
                }
            case .tell: SetupTell(flow: flow, onEnd: onEnd)
            }
        }
        .transition(.opacity)
        .animation(NudgeMotion.page(reduceMotion: reduceMotion), value: flow.step)
        .crisisScreen(
            isPresented: Binding {
                flow.saving?.crisisShown ?? false
            } set: {
                flow.saving?.crisisShown = $0
            }
        )
        // One sky under both screens while they change.
        .nudgeSky()
    }
}
