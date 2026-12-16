import Foundation
import NudgeUI
import Observation

/// The check-in (main spec F7, "Settling a day"; frames `Sheet/check-in · …`): the days waiting, your answers while
/// you pick (nothing counts until Submit). It opens by itself on the first open with something waiting; Later closes
/// it and the pill brings it back.
@MainActor @Observable final class CheckInStore {
    /// One answer as Submit sends it.
    struct Sent: Equatable, Sendable {
        let day: String
        let bubbleId: String
        let friendId: String?
        let answer: CheckInAnswer
        /// After a No: what's asked under it, or nil.
        let stillWant: StillWant?
    }

    private(set) var days: [CheckInDay] = []
    /// Your picks by row, until Submit.
    var answers: [String: CheckInAnswer] = [:]
    /// What you picked under a No, by row.
    var stillWant: [String: StillWant] = [:]
    /// The sheet is showing.
    var shown = false
    private(set) var submitting = false
    /// The last Submit didn't go through: the sheet says so and keeps your answers.
    private(set) var failed = false
    /// The next read that finds something waiting opens the sheet by itself: on opening the app, and each time it
    /// comes back to the front.
    var opensOnNextRead = true
    private let source: any CheckInSource
    /// Goes up as each read starts, and as a Submit starts and ends. Only the newest read's answer is kept: an older
    /// one may hold days Submit has just settled, or drop a day a newer read added and its answers (from CodeRabbit).
    private var generation = 0

    init(source: any CheckInSource) { self.source = source }

    var rows: [CheckInRow] { days.flatMap(\.rows) }

    /// Rows that still need an answer before Submit (a promise to yourself may be left blank), and picks under a No
    /// still waiting for their day.
    var left: Int {
        rows.filter { $0.needsAnswer && answers[$0.id] == nil }.count
            + stillWant.filter { answers[$0.key] == .no && $0.value.needsDay }.count
    }

    var canSubmit: Bool { !days.isEmpty && left == 0 && !submitting }

    /// Reads what's waiting. A failed read keeps what was there, and so does one that a newer read or a Submit
    /// overtook.
    func read() async {
        generation += 1
        let mine = generation
        guard let waiting = await source.waiting(), mine == generation else { return }
        days = waiting
        let ids = Set(rows.map(\.id))
        answers = answers.filter { ids.contains($0.key) }
        stillWant = stillWant.filter { ids.contains($0.key) }
        // The read after opening the app decides, even when nothing waits, so a later one never pops the sheet open.
        if opensOnNextRead {
            opensOnNextRead = false
            if !days.isEmpty { shown = true }
        }
        // Nothing waits any more (closed by itself, or settled elsewhere): an open sheet would be empty.
        if days.isEmpty { shown = false }
    }

    func pick(_ answer: CheckInAnswer, for row: CheckInRow) {
        answers[row.id] = answer
        // A No on a promise asks "Still want to…?", with Skip picked.
        if answer == .no && row.kind == .promise {
            if stillWant[row.id] == nil { stillWant[row.id] = .skip }
        } else {
            stillWant[row.id] = nil
        }
        failed = false
    }

    /// Sends every answer and, when it went through, empties the check-in and returns what it sent. Answers the sheet
    /// only: what Submit settled (pips, stars, the streak) is read again with Today. nil when nothing went in: it
    /// failed (`failed` says so), or it was already settled and the check-in was read again.
    func submit() async -> [Sent]? {
        guard canSubmit else { return nil }
        submitting = true
        generation += 1
        defer { submitting = false }
        let sent = rows.compactMap { row in
            answers[row.id].map {
                Sent(
                    day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, answer: $0,
                    stillWant: $0 == .no ? stillWant[row.id] : nil)
            }
        }
        let submitted = await source.submit(actionId: UUID().uuidString, answers: sent)
        generation += 1
        failed = submitted == .failed
        switch submitted {
        case .failed:
            // Some of it may no longer wait (a day closed while you answered): read again, which drops those rows and
            // keeps your answers for the rest, so a retry sends only what still waits. Offline, it keeps everything.
            await read()
            return nil
        case .settled:
            days = []
            answers = [:]
            stillWant = [:]
            shown = false
            return sent
        case .reload:
            // Already settled (a resend, or it closed by itself): show what still waits, if anything, and none of
            // these answers went in. The days shown are settled, so a read that fails leaves nothing; whichever read
            // brings what still waits opens it.
            days = []
            answers = [:]
            stillWant = [:]
            shown = false
            opensOnNextRead = true
            await read()
            return nil
        }
    }

    /// The soonest closing time of the days waiting.
    var closesAt: Date? { days.map(\.closesAt).min() }

    /// "8:40 PM".
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
