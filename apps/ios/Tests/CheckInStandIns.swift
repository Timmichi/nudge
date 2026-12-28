import NudgeUI

@testable import Nudge

/// Stands in for the server at `CheckInSource`: what waits (nil: the read fails), and what each answer sent comes to.
@MainActor final class CheckInServer: CheckInSource {
    var rows: [CheckInRow]?
    /// What the next answers come to: saved unless set.
    var answersCome: CheckInSent?
    /// Friends whose answer the server breaks on.
    var breaksOn: Set<String> = []
    private(set) var sent: [CheckInSend] = []
    /// Holds the next answer until `held` is resumed, as a slow network would.
    var holdNext = false
    private(set) var held: CheckedContinuation<Void, Never>?

    init(_ rows: [CheckInRow]?) { self.rows = rows }

    func waiting() async -> [CheckInRow]? { rows }

    func answer(_ send: CheckInSend) async -> CheckInSent {
        sent.append(send)
        if holdNext {
            holdNext = false
            await withCheckedContinuation { held = $0 }
        }
        if let answersCome { return answersCome }
        if breaksOn.contains(send.friendId) { return .serverError }
        // Didn't leaves it open, but the question doesn't come back.
        rows?.removeAll { $0.id == send.rowId }
        return .saved(stars: StarsNow(total: 400, week: 270))
    }

    func letGo() {
        held?.resume()
        held = nil
    }
}

extension CheckInRow {
    // Wed Dec 30's two questions, as the board draws them.
    static let mom = CheckInRow(
        day: "2026-12-30", bubbleId: "call", friendId: "mom", name: "Mom", kind: .promise, title: "Call Mom")
    static let leo = CheckInRow(
        day: "2026-12-30", bubbleId: "due", friendId: "leo", name: "Leo", kind: .dueDay, title: "Text Leo")
}
