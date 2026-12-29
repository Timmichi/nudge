import NudgeUI
import SwiftUI

/// The first setup, one screen at a time (specs/019-first-setup).
struct SetupView: View {
    let flow: SetupFlow
    /// "I already have an account".
    let onAccount: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch flow.step {
            case .friend: SetupPickFriend(flow: flow, onAccount: onAccount)
            case .closeness: SetupCloseness(flow: flow)
            case .news: SetupWhatsNew(flow: flow)
            case .bubble: SetupBubble(flow: flow)
            }
        }
        .transition(.opacity)
        .animation(NudgeMotion.page(reduceMotion: reduceMotion), value: flow.step)
        // One sky under both screens while they change.
        .nudgeSky()
    }
}

#if DEBUG
    /// -setup (Xcode builds only): the setup from the start, or from `-step 2` with a made-up friend picked. Add
    /// `-long` for a friend with a long name.
    struct SetupSample: View {
        @State private var flow = SetupFlow(
            at: .init(rawValue: UserDefaults.standard.integer(forKey: "step")) ?? .friend)

        var body: some View {
            SetupView(flow: flow, onAccount: {}).onAppear {
                guard flow.step != .friend, flow.friend.firstName.isEmpty else { return }
                let long = CommandLine.arguments.contains("-long")
                flow.type(first: long ? "Bartholomew-Christopher" : "Leo", last: "Park")
                flow.answer(rhythmDays: 14)
                flow.answer(long ? .typed("Got a puppy") : .job)
            }
        }
    }
#endif
