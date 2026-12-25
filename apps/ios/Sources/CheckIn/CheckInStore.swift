import Foundation
import NudgeUI
import Observation

/// The check-in (main spec F7, "Settling a day"; specs/008-stars-streak, "Answers count on Save"; frames
/// `Sheet/check-in · …`): the days waiting, and each row's answer, picked with a tap and saved with Save. It opens by
/// itself on the first open with something waiting; Finish later closes it and the pill brings it back.
@MainActor @Observable final class CheckInStore {
    /// The stars chip's new numbers after a saved answer paid or took back stars (`object` is a `StarsNow`). Today
    /// reads it, so the chip moves as it saves.
    static let starsMoved = Notification.Name("CheckInStore.starsMoved")

    private(set) var days: [CheckInDay] = []
    /// Each row's saved answer.
    private(set) var given: [String: CheckInGiven] = [:]
    /// What's picked and not saved yet, by row. It outlives the sheet, so Finish later keeps it.
    private(set) var picks: [String: CheckInTap] = [:]
    /// Rows whose last save didn't go through: they say "Couldn't save · Try again" and keep their pick.
    private(set) var couldntSave: Set<String> = []
    /// Rows that stopped waiting while the sheet was open, and why, in their line's words. They stay, faded, until the
    /// sheet closes, so nothing disappears under your finger (Tim, 2026-12-24).
    private(set) var notNeeded: [String: String] = [:]
    /// Days that settled or closed while the sheet was open: their rows go quiet.
    private(set) var closedDays: Set<String> = []
    private(set) var isSaving = false
    /// The sheet is showing.
    var shown = false
    /// The next read that finds something waiting opens the sheet by itself: on opening the app, and each time it
    /// comes back to the front.
    var opensOnNextRead = true
    private let source: any CheckInSource
    /// When the last answer saved. A day all answered settles on a read of Today at least 10 seconds after it
    /// (specs/008-stars-streak, "When a day settles"), so leaving the sheet sooner reads Today again then.
    private(set) var lastSaved: Date?
    /// Goes up as each read starts and as each answer comes back. Only the newest read's answer is kept: an older one
    /// may not have an answer that has saved since (from CodeRabbit).
    private var generation = 0
    /// A changed answer saved, which can bring back a row the earlier one took away: only a read shows it, so this
    /// stays until one succeeds.
    private var changedSinceRead = false
    private var lastSave: Task<Void, Never>?

    init(source: any CheckInSource) { self.source = source }

    var rows: [CheckInRow] { days.flatMap(\.rows) }

    /// The answer a row shows: the one picked, else the saved one.
    func shownAnswer(_ row: CheckInRow) -> CheckInAnswer? { picks[row.id]?.answer ?? given[row.id]?.answer }

    /// What a row shows picked under a No (Skip for a plain No).
    func shownThen(_ row: CheckInRow) -> StillWant? {
        guard shownAnswer(row) == .no, row.kind == .promise else { return nil }
        if let pick = picks[row.id] { return pick.then ?? .skip }
        return given[row.id]?.then ?? .skip
    }

    /// The row can't be answered any more: its day settled or closed, or it stopped waiting.
    func isQuiet(_ row: CheckInRow) -> Bool { closedDays.contains(row.day) || notNeeded[row.id] != nil }

    /// Rows with no saved answer that can still have one. One that may be left blank counts here too: the footer is
    /// Back to Today only once every row is answered (specs/008-stars-streak, "Answers count on Save").
    var left: Int { rows.filter(unanswered).count }

    /// Nothing left to answer or save: the footer is Back to Today.
    var done: Bool { !days.isEmpty && left == 0 && picks.isEmpty && couldntSave.isEmpty && !isSaving }

    /// Every row has a saved answer, or needs none ("All answered and saved"); a day that closed with rows unanswered
    /// isn't.
    var allAnswered: Bool { !days.isEmpty && rows.allSatisfy { given[$0.id] != nil || notNeeded[$0.id] != nil } }

    /// Something is saved and nothing else is picked: the footer says Saved · Finish later.
    var allPicksSaved: Bool { !given.isEmpty && picks.isEmpty && couldntSave.isEmpty }

    /// A saved answer has a change not saved yet, on a day with nothing else to answer: closing the sheet settles that
    /// day with the saved answer, so the link under Save says "Close without saving".
    var closingLosesAChange: Bool {
        picks.values.contains { pick in
            given[pick.row.id] != nil
                && !rows.contains { $0.day == pick.row.day && $0.needsAnswer && unanswered($0) }
        }
    }

    /// Something picked can be saved: Save is on. A pick still waiting for its day can't be.
    var canSave: Bool { picks.values.contains { !$0.needsDay } }

    /// Days that closed with a row left unanswered: the sheet says when.
    var closedUnanswered: [CheckInDay] {
        days.filter { day in
            closedDays.contains(day.day) && day.rows.contains { given[$0.id] == nil && notNeeded[$0.id] == nil }
        }
    }

    /// Reads what's waiting, with the answers already saved. A failed read keeps what was there, and so does one a
    /// newer read or a saved answer overtook. Rows keep the order they were shown in.
    func read() async {
        guard await refresh() == .taken, opensOnNextRead else { return }
        // The read after opening the app decides, even when nothing waits, so a later one never pops the sheet open.
        // A day all answered stays listed until it settles; it doesn't open the sheet (/code-review).
        opensOnNextRead = false
        if left > 0 { shown = true }
    }

    private enum Refreshed { case taken, overtaken, failed }

    @discardableResult private func refresh() async -> Refreshed {
        generation += 1
        let mine = generation
        guard let waiting = await source.waiting() else { return .failed }
        guard mine == generation else { return .overtaken }
        take(waiting)
        return .taken
    }

    /// The server's days, in place of the ones shown. While the sheet is open nothing on it leaves: a row or a day that
    /// no longer waits stays, quiet, with its saved answer. Once another day starts waiting it's a new check-in, and
    /// the finished days go.
    private func take(_ waiting: [CheckInDay]) {
        let before = shown ? days : []
        let order = rows.map(\.id)
        let fresh = Set(waiting.flatMap(\.rows).map(\.id))
        notNeeded = shown ? notNeeded.filter { !fresh.contains($0.key) } : [:]
        let newDay = waiting.contains { day in !before.contains { $0.day == day.day } }
        let gone = newDay ? [] : before.filter { old in !waiting.contains { $0.day == old.day } }
        closedDays = Set(gone.map(\.day))
        let kept = Set(before.flatMap(\.rows).map(\.id)).subtracting(fresh)
        given = given.filter { kept.contains($0.key) }
        days =
            waiting.map { day in
                var day = day
                let left = (before.first { $0.day == day.day }?.rows ?? []).filter { !fresh.contains($0.id) }
                for row in left where notNeeded[row.id] == nil { notNeeded[row.id] = "No answer needed now" }
                day.rows = Self.ordered(day.rows + left, as: order)
                return day
            } + gone
        days.sort { $0.day < $1.day }
        for row in rows { if let answer = row.given, given[row.id] == nil { given[row.id] = answer } }
        let open = Set(rows.filter { !isQuiet($0) }.map(\.id))
        // A pick the server has already (its reply was lost) is saved.
        picks = picks.filter { open.contains($0.key) && !isSaved($0.value) }
        couldntSave.formIntersection(picks.keys)
        changedSinceRead = false
    }

    /// Rows already shown keep their place; new ones go after them, in the server's order.
    private static func ordered(_ rows: [CheckInRow], as order: [String]) -> [CheckInRow] {
        rows.enumerated().sorted { a, b in
            let (x, y) = (order.firstIndex(of: a.element.id), order.firstIndex(of: b.element.id))
            if x != y { return (x ?? .max) < (y ?? .max) }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Yes, No, Move to today or Skip on a row. A No on a promise is the plain No; what's under it is
    /// `pick(then:for:)`.
    func pick(_ answer: CheckInAnswer, for row: CheckInRow) {
        // The answer it shows already: nothing changes, so a No keeps what's picked under it (/code-review).
        if shownAnswer(row) == answer {
            if picks[row.id] == nil { couldntSave.remove(row.id) }
            return
        }
        // Back to the saved answer, with what was picked under it.
        pick(answer, then: given[row.id]?.answer == answer ? given[row.id]?.then : nil, for: row)
    }

    /// A pick under a No: Skip is the plain No; a pick that needs a day shows the days and waits for one.
    func pick(then: StillWant, for row: CheckInRow) { pick(.no, then: then == .skip ? nil : then, for: row) }

    private func pick(_ answer: CheckInAnswer, then: StillWant?, for row: CheckInRow) {
        guard !isSaving, !isQuiet(row) else { return }
        couldntSave.remove(row.id)
        let tap = CheckInTap(actionId: UUID().uuidString, row: row, answer: answer, then: then)
        picks[row.id] = isSaved(tap) ? nil : tap
    }

    /// The row's saved answer is this one.
    private func isSaved(_ tap: CheckInTap) -> Bool {
        given[tap.row.id].map { $0.answer == tap.answer && $0.then == tap.then } ?? false
    }

    /// The order Save sends in. A Yes for a friend takes away their rhythm nudge, so rhythm nudges go first and keep
    /// their own answer. Move to today goes last: seeing the friend covers it, and the row should say so.
    private static func turn(_ tap: CheckInTap) -> Int {
        if tap.answer == .moveToToday { return 3 }
        switch tap.row.kind {
        case .rhythm: return 0
        case .justInTime, .birthday: return 1
        case .promise: return 2
        }
    }

    /// Saves every row picked; the rest wait. "Couldn't save · Try again" is the same: a pick keeps its `actionId`, so
    /// it counts once if the first try did go in.
    func save() {
        guard canSave, !isSaving else { return }
        isSaving = true
        lastSave = Task {
            await sendPicks()
            isSaving = false
        }
    }

    /// Waits for the last Save to finish.
    func finishSaving() async { await lastSave?.value }

    private func sendPicks() async {
        couldntSave = []
        let ready = rows.compactMap { picks[$0.id] }.filter { !$0.needsDay }
        let toSend = (0...3).flatMap { turn in ready.filter { Self.turn($0) == turn } }
        var refused: [String] = []
        sending: for tap in toSend {
            let row = tap.row
            // An answer saved just now can have taken this row away.
            guard picks[row.id] != nil else { continue }
            let result = await source.answer(tap)
            // A read that started before this answer came back may not have it.
            generation += 1
            switch result {
            case .saved(let answer, let stars, let closed, let standing):
                // A changed answer can bring back a row the earlier one took away (/code-review).
                if given[row.id] != nil { changedSinceRead = true }
                given[row.id] = answer
                picks[row.id] = nil
                if let i = days.firstIndex(where: { $0.day == row.day }) { days[i].standing = standing }
                lastSaved = .now
                NotificationCenter.default.post(name: Self.starsMoved, object: stars)
                for id in closed where given[id] == nil {
                    notNeeded[id] = "Covered by your other answer"
                    picks[id] = nil
                }
            case .notWaiting:
                refused.append(row.id)
            case .failed:
                // The network is down: the rest would wait for it one by one.
                couldntSave = Set(toSend.map(\.row.id).filter { picks[$0] != nil && !refused.contains($0) })
                break sending
            }
        }
        guard changedSinceRead || !refused.isEmpty else { return }
        let read = await refresh()
        // Refused, and still waiting: the row says so, never looking saved or untapped with nothing said (Claude's
        // review on #645). With the check-in read again the pick itself can't be saved (its day has passed, say), so
        // it goes and the row asks for another; if the read failed too, Try again sends it again.
        for id in refused where picks[id] != nil {
            couldntSave.insert(id)
            if read == .taken { picks[id] = nil }
        }
    }

    /// The soonest closing time of the days waiting.
    var closesAt: Date? { days.filter { !closedDays.contains($0.day) }.map(\.closesAt).min() }

    /// "8:40 PM".
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
