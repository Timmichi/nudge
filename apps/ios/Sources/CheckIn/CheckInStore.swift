import Foundation
import NudgeUI
import Observation

/// The check-in (specs/008-stars-streak, "The check-in"): what nobody ticked off, and each question's answer, picked
/// with a tap and sent by Save. It opens by itself on the first open with something waiting; Finish later closes it and
/// the "2 to answer" pill brings it back.
@MainActor @Observable final class CheckInStore {
    /// The stars chip's new numbers after a saved answer paid or took back stars (`object` is a `StarsNow`).
    static let starsMoved = Notification.Name("CheckInStore.starsMoved")

    private(set) var rows: [CheckInRow] = []
    /// What's picked and not saved yet, by question. It outlives the sheet, so Finish later keeps it.
    private(set) var picks: [String: CheckInPick] = [:]
    /// Questions whose last save didn't go through: "Couldn't save · Try again".
    private(set) var couldntSave: Set<String> = []
    /// Questions whose pick the server won't take any more, so they need another one.
    private(set) var pickAgain: Set<String> = []
    /// Rows that stopped waiting while the sheet was open, and why. They stay until it closes, so nothing disappears
    /// under your finger (Tim, 2026-12-24).
    private(set) var notNeeded: [String: String] = [:]
    private(set) var isSaving = false
    /// The sheet is showing.
    var shown = false
    /// The next read that finds something waiting opens the sheet by itself: on opening the app, and each time it
    /// comes back to the front.
    var opensOnNextRead = true
    /// The last read didn't get through.
    private var couldntRead = false
    /// It may still open by itself. A read that failed ends its turn, so it doesn't hold back what waits for it.
    var mayOpen: Bool { opensOnNextRead && !couldntRead }
    private let source: any CheckInSource
    /// Goes up as each read starts and as each answer comes back. Only the newest read's answer is kept: an older one
    /// may not have an answer that has saved since.
    private var generation = 0
    private var lastSave: Task<Void, Never>?

    init(source: any CheckInSource) { self.source = source }

    var questions: [CheckInQuestion] { CheckInQuestion.of(rows) }

    /// The answer a question shows: the one picked, else the saved one.
    func shownPick(_ question: CheckInQuestion) -> CheckInPick? { picks[question.id] ?? question.saved }

    /// Why a question can't be answered any more; nil while it can.
    func quiet(_ question: CheckInQuestion) -> String? {
        let why = question.rows.compactMap { notNeeded[$0.id] }
        return why.count == question.rows.count ? why.first : nil
    }

    private func waits(_ row: CheckInRow) -> Bool { row.given == nil && notNeeded[row.id] == nil }

    /// Questions still to answer: "2 to answer".
    var left: Int { questions.filter { $0.rows.contains(where: waits) }.count }

    /// Every question is answered and saved: the footer is Back to Today.
    var done: Bool { !rows.isEmpty && left == 0 && picks.isEmpty && !isSaving }

    /// The questions Save would send.
    private var ready: [CheckInQuestion] { questions.filter { picks[$0.id]?.isReady(for: $0) == true } }

    var canSave: Bool { !ready.isEmpty }

    /// Reads what's waiting, with today's answers. A failed read keeps what was there, and so does one that a newer
    /// read or a saved answer overtook.
    func read() async {
        guard await refresh(), opensOnNextRead else { return }
        // The read after opening the app decides, even when nothing waits, so a later one never pops the sheet open.
        opensOnNextRead = false
        if left > 0 { shown = true }
    }

    private func refresh() async -> Bool {
        generation += 1
        let mine = generation
        couldntRead = false
        let read = await source.waiting()
        guard mine == generation else { return false }
        couldntRead = read == nil
        guard let waiting = read else { return false }
        take(waiting)
        return true
    }

    /// The server's rows, in place of the ones shown. While the sheet is open nothing on it leaves or moves.
    private func take(_ waiting: [CheckInRow]) {
        let fresh = Set(waiting.map(\.id))
        let gone = shown ? rows.filter { !fresh.contains($0.id) } : []
        notNeeded = notNeeded.filter { why in gone.contains { $0.id == why.key } }
        for row in gone where waits(row) { notNeeded[row.id] = "No answer needed now." }
        if shown {
            let shownIds = rows.map(\.id)
            rows =
                rows.map { old in waiting.first { $0.id == old.id } ?? old }
                + waiting.filter { !shownIds.contains($0.id) }
        } else {
            rows = waiting
        }
        let now = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        // A pick stays while its question is the same one, still waits, and doesn't have that answer already (its reply
        // was lost).
        picks = picks.filter { id, pick in
            guard let question = now[id], quiet(question) == nil else { return false }
            return Set(pick.actionIds.keys) == Set(question.rows.map(\.id)) && !isSaved(pick, in: question)
        }
        couldntSave.formIntersection(picks.keys)
        pickAgain.formIntersection(now.keys)
    }

    private func isSaved(_ pick: CheckInPick, in question: CheckInQuestion) -> Bool {
        question.rows.allSatisfy { $0.given == pick.given(for: $0, in: question) }
    }

    /// Picks an answer; nothing is sent before Save.
    func pick(_ answer: CheckInAnswer, for question: CheckInQuestion) {
        guard shownPick(question)?.answer != answer else { return }
        let saved = question.saved
        pick(saved?.answer == answer ? saved : CheckInPick(answer, for: question), for: question)
    }

    /// What you did, under a Yes to a due day.
    func pick(_ countsAs: CountsAs, for question: CheckInQuestion) {
        pick(CheckInPick(.yes, countsAs: countsAs, for: question), for: question)
    }

    /// Ticks or unticks a date, under a Yes to several.
    func tick(_ date: String, for question: CheckInQuestion) {
        let dates = (shownPick(question)?.dates ?? []).symmetricDifference([date])
        pick(CheckInPick(.yes, dates: dates, for: question), for: question)
    }

    private func pick(_ pick: CheckInPick?, for question: CheckInQuestion) {
        guard !isSaving, quiet(question) == nil else { return }
        couldntSave.remove(question.id)
        pickAgain.remove(question.id)
        picks[question.id] = pick.flatMap { isSaved($0, in: question) ? nil : $0 }
    }

    /// Sends every answer picked; the other questions wait.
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
        // Due days first: a kept promise catches you up with that friend, which would take the due day's question away
        // before its own answer went.
        let toSend = ready.filter { $0.kind == .dueDay } + ready.filter { $0.kind == .promise }
        var refused: Set<String> = []
        sending: for question in toSend {
            guard let pick = picks[question.id] else { continue }
            for row in question.rows where notNeeded[row.id] == nil {
                let given = pick.given(for: row, in: question)
                guard row.given != given, let actionId = pick.actionIds[row.id] else { continue }
                let sent = await source.answer(CheckInSend(actionId: actionId, row: row, given: given))
                // A read that started before this answer came back may not have it.
                generation += 1
                switch sent {
                case .saved(let stars, let closed):
                    if let i = rows.firstIndex(where: { $0.id == row.id }) { rows[i].given = given }
                    NotificationCenter.default.post(name: Self.starsMoved, object: stars)
                    for other in rows where closed.contains(other.id) && waits(other) {
                        notNeeded[other.id] = "Covered by your other answer."
                    }
                case .notWaiting:
                    refused.insert(question.id)
                case .failed:
                    // The network is down: the rest would wait for it one by one.
                    couldntSave = Set(toSend.map(\.id).filter { picks[$0] != nil && !refused.contains($0) })
                    break sending
                }
            }
            if !refused.contains(question.id) { picks[question.id] = nil }
        }
        // Another answer in place of a saved one can bring back a question the first one took away.
        let read = await refresh()
        for id in refused where picks[id] != nil {
            // Read again and still waiting: that pick can't be saved, so the question asks for another.
            if read {
                picks[id] = nil
                pickAgain.insert(id)
            } else {
                couldntSave.insert(id)
            }
        }
    }
}
