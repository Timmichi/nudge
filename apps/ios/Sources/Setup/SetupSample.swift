#if DEBUG
    import Foundation
    import HTTPTypes
    import NudgeUI
    import OpenAPIRuntime
    import SwiftUI

    /// -setup (Xcode builds only): the setup from the start, or from `-step 2` with a made-up friend picked. Add
    /// `-long` for a friend with a long name, `-later` for nothing done yet, `-planned` for a promise made, `-failed`
    /// for a friend that couldn't be saved, or `-account` for signing in.
    struct SetupSample: View {
        @State private var flow = SetupFlow(
            at: .init(rawValue: UserDefaults.standard.integer(forKey: "step")) ?? .friend)

        var body: some View {
            if has("-account") {
                SetupHasAccount(session: nil, onBack: {}, onEnd: {})
            } else if has("-failed") {
                SetupNotSaved(name: "Leo", parts: [.friend], retry: {}, skip: {})
            } else {
                SetupView(flow: flow, onAccount: {}, onEnd: {}).onAppear {
                    guard flow.step != .friend, flow.friend.firstName.isEmpty else { return }
                    let long = has("-long")
                    let ending = flow.step
                    flow.type(first: long ? "Bartholomew-Christopher" : "Leo", last: "Park")
                    flow.answer(rhythmDays: 14)
                    flow.answer(long ? .typed("Got a puppy") : .job)
                    if ending.rawValue >= SetupFlow.Step.flame.rawValue {
                        showEnd(later: has("-later"))
                        while flow.step != ending { flow.next() }
                        flow.planned = has("-planned")
                    }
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
                    streak: later ? 0 : 1, flame: Flame(state: later ? .paused : .going, late: [])),
                api: Client(serverURL: URL(filePath: "/sample"), transport: NoServer()))
        }

        /// The sample has no server: nothing it asks for is answered.
        private struct NoServer: ClientTransport {
            func send(_: HTTPRequest, body _: HTTPBody?, baseURL _: URL, operationID _: String) async throws
                -> (HTTPResponse, HTTPBody?)
            {
                throw URLError(.notConnectedToInternet)
            }
        }
    }
#endif
