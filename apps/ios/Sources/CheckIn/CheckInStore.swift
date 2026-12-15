import Foundation
import NudgeUI
import Observation

/// The check-in (main spec F7, "Settling a day"; frames `Sheet/check-in · …`): the days waiting, your answers while
/// you pick (nothing counts until Submit), and the "to settle" pill's words. It opens by itself on the first open with
/// something waiting; Later closes it and the pill brings it back.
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

    init(source: any CheckInSource) { self.source = source }

    var rows: [CheckInRow] { days.flatMap(\.rows) }

    /// Rows that still need an answer before Submit (a promise to yourself may be left blank), and picks under a No
    /// still waiting for their day.
    var left: Int {
        rows.filter { $0.needsAnswer && answers[$0.id] == nil }.count
            + stillWant.filter { answers[$0.key] == .no && $0.value.needsDay }.count
    }

    var canSubmit: Bool { !days.isEmpty && left == 0 && !submitting }

    /// Reads what's waiting. A failed read keeps what was there.
    func read() async {
        guard let waiting = await source.waiting() else { return }
        days = waiting
        let ids = Set(rows.map(\.id))
        answers = answers.filter { ids.contains($0.key) }
        stillWant = stillWant.filter { ids.contains($0.key) }
        if opensOnNextRead && !days.isEmpty {
            opensOnNextRead = false
            shown = true
        }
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
        defer { submitting = false }
        let sent = rows.compactMap { row in
            answers[row.id].map {
                Sent(
                    day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, answer: $0,
                    stillWant: $0 == .no ? stillWant[row.id] : nil)
            }
        }
        switch await source.submit(actionId: UUID().uuidString, answers: sent) {
        case .failed:
            failed = true
            return nil
        case .settled:
            days = []
            answers = [:]
            stillWant = [:]
            shown = false
            return sent
        case .reload:
            // Already settled (a resend, or it closed by itself): show what still waits, if anything, and none of
            // these answers went in.
            answers = [:]
            stillWant = [:]
            await read()
            shown = !days.isEmpty
            return nil
        }
    }

    /// The soonest closing time of the days waiting.
    var closesAt: Date? { days.map(\.closesAt).min() }

    /// The pill under the strip while anything waits, about the day that closes soonest (main spec F7, wording
    /// 2026-12-15): "3 to settle · Monday counts as missed at 8:40 PM", or "Settle by 8:40 PM to keep your 12-day
    /// streak" when that day would end it. In the last hour the time counts down ("… in 42 min"), and once it's past it
    /// says "now". nil with nothing waiting.
    func pillWords(now: Date) -> String? {
        guard let soonest = days.min(by: { $0.closesAt < $1.closesAt }) else { return nil }
        let minutes = Int(soonest.closesAt.timeIntervalSince(now) / 60)
        // The pill wraps to two lines; no-break spaces and hyphen keep "at 8:40 PM", "in 42 min" and "12-day" whole.
        let at = Self.time(soonest.closesAt)
        // Past its closing time the server settles it on its next run, and the next read takes it away.
        let soon = minutes <= 0 ? "now" : minutes < 60 ? "in\u{A0}\(minutes)\u{A0}min" : nil
        if soonest.streakAtRisk {
            return "Settle \(soon ?? "by\u{A0}\(at)") to keep your \(soonest.streak)\u{2011}day streak"
        }
        let weekday = LocalDay.words(soonest.day, .dateTime.weekday(.wide))
        return "\(rows.count) to settle · \(weekday) counts as missed \(soon ?? "at\u{A0}\(at)")"
    }

    /// "8:40 PM".
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
