import NudgeUI
import SwiftUI

/// The first setup, one screen at a time (specs/019-first-setup).
struct SetupView: View {
    let flow: SetupFlow
    /// Nil in the -setup sample.
    var session: SessionStore?
    /// "I already have an account".
    let onAccount: () -> Void
    /// On to Today.
    let onEnd: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch flow.step {
            case .friend: SetupPickFriend(flow: flow, onAccount: onAccount)
            case .closeness: SetupCloseness(flow: flow)
            case .news: SetupWhatsNew(flow: flow)
            case .bubble: SetupBubble(flow: flow)
            case .signIn: SetupSignIn(flow: flow, session: session, onSkip: onEnd)
            case .flame: SetupFlame(flow: flow)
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

#if DEBUG
    /// -setup (Xcode builds only): the setup from the start, or from `-step 2` with a made-up friend picked. Add
    /// `-long` for a friend with a long name, `-later` for nothing done yet, or `-failed` for a friend that couldn't be
    /// saved.
    struct SetupSample: View {
        @State private var flow = SetupFlow(
            at: .init(rawValue: UserDefaults.standard.integer(forKey: "step")) ?? .friend)

        var body: some View {
            if has("-failed") {
                SetupNotSaved(name: "Leo", parts: [.friend], retry: {}, skip: {})
            } else {
                SetupView(flow: flow, onAccount: {}, onEnd: {}).onAppear {
                    guard flow.step != .friend, flow.friend.firstName.isEmpty else { return }
                    let long = has("-long")
                    let last = flow.step == .flame
                    flow.type(first: long ? "Bartholomew-Christopher" : "Leo", last: "Park")
                    flow.answer(rhythmDays: 14)
                    flow.answer(long ? .typed("Got a puppy") : .job)
                    if last { showEnd(later: has("-later")) }
                }
            }
        }

        private func has(_ argument: String) -> Bool { CommandLine.arguments.contains(argument) }

        /// Leo as the server would answer, after a text or after Not now.
        private func showEnd(later: Bool) {
            let today = NudgeDay.of(.now)
            if !later { flow.finish(.text, asked: true) }
            flow.show(
                FriendItem(
                    id: "leo", name: flow.friend.firstName, firstName: flow.friend.firstName, middleName: nil,
                    lastName: "Park", contactId: nil, rhythmDays: 14, rhythmDueOn: LocalDay.adding(14, to: today),
                    birthday: nil, pips: 3, onBreak: nil, status: ""),
                board: TodayBoard(
                    hasFriends: true, days: [], stars: .init(total: later ? 100 : 110, week: 10, weekLimit: 400),
                    streak: later ? 0 : 1, flame: Flame(state: later ? .paused : .going, late: [])))
        }
    }
#endif
