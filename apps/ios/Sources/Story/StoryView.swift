import NudgeUI
import SwiftUI

/// The setup (specs/019-first-setup), from the light on. The sky, Nudge and your friend's light stay while the screens
/// change.
struct StoryView: View {
    let flow: StoryFlow
    /// Nil in the -story sample, which has no server.
    var session: SessionStore?
    /// "I already have an account"; nil in practice, where you're signed in.
    var onAccount: (() -> Void)?
    /// On to Today; true when Nudge should tell you on the day it's back.
    let onEnd: (_ tellsMe: Bool) -> Void
    @State private var trick: NudgeFilm.Move?
    /// Nudge has hopped out of its UFO.
    @State private var isOut = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var flow = flow
        ZStack {
            StoryScene(
                step: flow.step, friend: flow.fullName.isEmpty ? nil : flow.fullName,
                photo: flow.photo, trick: $trick, isOut: flow.step != .arrival || isOut)
            page.id(flow.step).transition(.swapped)
        }
        .modifier(StoryRoom())
        .animation(StoryMotion.move(reduceMotion), value: flow.step)
        .sensoryFeedback(.impact(weight: .light), trigger: flow.step)
        .onChange(of: flow.step) { _, step in
            if step == .text || step == .goodbye { trick = .joy }
        }
        // It turns from night to morning by itself, whatever the iPhone is set to.
        .environment(\.colorScheme, .light)
        .crisisScreen(isPresented: $flow.crisisShown)
    }

    /// Without what couldn't be saved. The goodbye still comes when your friend is: it saves the reminder you asked for.
    private func leave() {
        if flow.isSaved { flow.go(to: .goodbye) } else { onEnd(false) }
    }

    @ViewBuilder private var page: some View {
        switch flow.step {
        case .arrival:
            StoryArrival(
                onAccount: onAccount, onSkip: { flow.go(to: .friend) }, isOut: $isOut, trick: $trick,
                onEnd: { flow.go(to: .friend) })
        case .hopes: StoryHopes(flow: flow)
        case .friend: StoryFriend(flow: flow)
        case .name: StoryName(flow: flow, isMissed: false)
        case .missed: StoryName(flow: flow, isMissed: true)
        case .comingUp: StoryComingUp(flow: flow)
        case .text: StoryText(flow: flow)
        case .light: StoryShare(flow: flow, trick: $trick)
        case .care: StoryCare(flow: flow)
        case .signIn: StorySignIn(flow: flow, session: session, onLeave: leave)
        case .goodbye: StoryGoodbye(flow: flow, session: session, onEnd: onEnd)
        }
    }
}

#if DEBUG
    /// -story (Xcode builds only): the setup's story, as far as it's built. Add -friend to start after the landing.
    struct StorySample: View {
        @State private var flow = StoryFlow(at: CommandLine.arguments.contains("-friend") ? .friend : .arrival)

        var body: some View { StoryView(flow: flow, onAccount: {}, onEnd: { _ in }) }
    }
#endif
