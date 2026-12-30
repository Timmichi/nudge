import NudgeUI
import SwiftUI

/// The setup's story (specs/019-first-setup), from the light on. The painting and Nudge stay while the screens change.
struct StoryView: View {
    let flow: StoryFlow
    /// Nil in the -story sample, which has no server.
    var session: SessionStore?
    /// "I already have an account"; nil in practice, where you're signed in.
    var onAccount: (() -> Void)?
    /// On to Today; true when Nudge should tell you on the day it's back.
    let onEnd: (_ tellsMe: Bool) -> Void
    /// How far down the screen each page's answers reach.
    @State private var answersEnds: [StoryFlow.Step: CGFloat] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var flow = flow
        ZStack {
            if flow.step == .arrival {
                StoryArrival(
                    onAccount: onAccount, onSkip: { flow.go(to: .hopes) }, onEnd: { flow.meetNudge() }
                )
                .transition(.opacity)
            } else {
                StoryBackdrop(
                    isSunrise ? .sunrise : .home,
                    isForm: ![.help, .didText, .light, .signIn, .goodbye].contains(flow.step))
                if let nudge {
                    GeometryReader { screen in
                        StoryStage { NudgeFilm(nudge.rest, height: 260).standing(at: nudge.spot) }
                            // Long answers come down to where it stands, and it makes room for them.
                            .opacity(flow.step != .help && answersEnd > 0.86 * screen.size.height ? 0 : 1)
                            .animation(.default, value: answersEnd)
                    }
                    .ignoresSafeArea()
                }
                // Inside the id, so the page that leaves keeps reporting as itself.
                page.environment(\.storyAnswersEnd, $answersEnds[flow.step])
                    .id(flow.step).transition(.swapped)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: flow.step)
        .crisisScreen(isPresented: $flow.crisisShown)
    }

    private var answersEnd: CGFloat { answersEnds[flow.step, default: 0] }

    /// From your text on, and for everyone at the end.
    private var isSunrise: Bool {
        switch flow.step {
        case .light, .goodbye: true
        case .care, .signIn: flow.textedAt != nil
        default: false
        }
    }

    /// Where Nudge is, out of the way of what you're answering.
    private var nudge: (spot: StorySpot, rest: NudgeFilm.Move)? {
        switch flow.step {
        case .arrival, .hopes, .name, .missed, .light, .care: nil
        case .help: (StoryArrival.nudge, .idle)
        case .friend: (StorySpot(52, 834, size: 0.38), .idle)
        case .comingUp: (StorySpot(330, 834, size: 0.42), .listen)
        case .text: (StorySpot(196, 834, size: 0.38), .idle)
        case .didText, .signIn, .goodbye: (StorySpot(196, 700), .idle)
        }
    }

    /// Without what couldn't be saved. The goodbye still comes when your friend is: it saves the reminder you asked for.
    private func leave() {
        if flow.isSaved { flow.go(to: .goodbye) } else { onEnd(false) }
    }

    @ViewBuilder private var page: some View {
        switch flow.step {
        case .arrival: EmptyView()
        case .hopes: StoryHopes(flow: flow, onAccount: onAccount)
        case .help: StoryHelp(flow: flow)
        case .friend: StoryFriend(flow: flow)
        case .name: StoryName(flow: flow, isMissed: false)
        case .missed: StoryName(flow: flow, isMissed: true)
        case .comingUp: StoryComingUp(flow: flow)
        case .text: StoryText(flow: flow)
        case .didText: StoryDidText(flow: flow)
        case .light: StoryShare(flow: flow)
        case .care: StoryCare(flow: flow)
        case .signIn: StorySignIn(flow: flow, session: session, onLeave: leave)
        case .goodbye: StoryGoodbye(flow: flow, session: session, onEnd: onEnd)
        }
    }
}

#if DEBUG
    /// -story (Xcode builds only): the setup's story, as far as it's built. Add -hopes to start after the talk.
    struct StorySample: View {
        @State private var flow = StoryFlow(at: CommandLine.arguments.contains("-hopes") ? .hopes : .arrival)

        var body: some View { StoryView(flow: flow, onAccount: {}, onEnd: { _ in }) }
    }
#endif
