#if DEBUG
    import Foundation
    import HTTPTypes
    import NudgeUI
    import OpenAPIRuntime
    import SwiftUI

    /// -setup (Xcode builds only): the setup from the start, or from `-step 3` with a made-up friend picked. Add
    /// `-beat 2` to open one screen of its opening, `-long` for a friend with a long name, `-later` for nothing done
    /// yet, `-planned` for a promise made, `-failed` for a friend that couldn't be saved, `-account` for signing in, or
    /// `-practice` for replaying it from Settings.
    struct SetupSample: View {
        @State private var flow = SetupFlow(
            at: .init(rawValue: UserDefaults.standard.integer(forKey: "step")) ?? .opening,
            practice: CommandLine.arguments.contains("-practice"))

        var body: some View {
            let beat = UserDefaults.standard.integer(forKey: "beat")
            if beat > 0 {
                SetupOpening(from: .init(rawValue: beat) ?? .hello, onAccount: {}, onDone: {})
            } else if has("-account") {
                SetupHasAccount(session: nil, onBack: {}, onEnd: {})
            } else if has("-failed") {
                SetupNotSaved(name: "Leo", parts: [.friend], retry: {}, skip: {})
            } else {
                SetupView(flow: flow, onAccount: flow.practice ? nil : {}, onEnd: {})
                    .overlay(alignment: .top) { if flow.practice { SetupPracticeBar(onClose: {}) } }
                    .onAppear {
                        guard flow.step != .opening, flow.friend.firstName.isEmpty else { return }
                        let long = has("-long")
                        let ending = flow.step
                        flow.type(first: long ? "Bartholomew-Christopher" : "Leo", last: "Park")
                        flow.answer(rhythmDays: 14)
                        flow.answer(long ? .typed("Got a puppy") : .job)
                        if ending.rawValue >= SetupFlow.Step.flame.rawValue {
                            if flow.practice {
                                flow.practise(with: board(later: has("-later")))
                            } else {
                                showEnd(later: has("-later"))
                            }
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
                board: board(later: later),
                api: Client(serverURL: URL(filePath: "/sample"), transport: NoServer()))
        }

        private func board(later: Bool) -> TodayBoard {
            TodayBoard(
                hasFriends: true, days: [], stars: .init(total: later ? 100 : 110, week: 10, weekLimit: 400),
                streak: later ? 0 : 1, flame: Flame(state: later ? .paused : .going, late: []))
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
