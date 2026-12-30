import Foundation

/// An answer given on Today, kept on this phone until the server has answered it (specs/020-offline, "Saving"). It
/// holds ids only, never a friend's name or a promise's words.
struct WaitingChange: Codable, Equatable, Identifiable, Sendable {
    enum What: Codable, Equatable, Sendable {
        /// `day` is an earlier one ("I did it earlier"); nil is the day it was tapped.
        case done(friendIds: [String]?, day: String?)
        case skip
    }

    /// The tap's id, the same on every try, so the server counts it once.
    let id: String
    let bubbleId: String
    let what: What
    /// When you tapped: the server counts it for that day.
    let madeAt: Date
    /// What the bubble showed, in the header's total until the server says.
    var stars = 0
    /// A try got no answer after it left the phone, so the server may have it: Undo has to ask.
    var mayHaveArrived = false
    /// Undo was tapped, but the server may have it: it's sent again to learn its change, then undone.
    var undone = false

    /// Sends it, and answers the change Undo takes back.
    func send(_ api: Client) async -> Saving.Answer<String> {
        switch what {
        case .done(let friendIds, let day):
            await PromiseCalls.keep(
                api, id: bubbleId, actionId: id, friendIds: friendIds, day: day, madeAt: madeAt
            ).map(\.changeId)
        case .skip: await NudgeCalls.skip(api, id: bubbleId, actionId: id, madeAt: madeAt)
        }
    }
}

extension Saving.Answer {
    /// A sign-in that ended isn't the server's no: the change waits for the same account.
    var waitingForSignIn: Self {
        if case .refused("unauthorized") = self { .failed(neverLeft: true) } else { self }
    }
}
