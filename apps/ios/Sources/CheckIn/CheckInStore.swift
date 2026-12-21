import Foundation
import NudgeUI
import Observation

/// The check-in (main spec F7, "Settling a day"; specs/008-stars-streak, "Each tap counts"; frames
/// `Sheet/check-in · …`): the days waiting, and each row's answer, saved on its tap. It opens by itself on the first
/// open with something waiting; Finish later closes it and the pill brings it back.
@MainActor @Observable final class CheckInStore {
    /// Kept for HomeView's Submit handler, which `submit()` never hands one to any more (removed with it, at the top
    /// of this stack).
    struct Sent: Equatable, Sendable {
        let day: String
        let bubbleId: String
        let friendId: String?
        let answer: CheckInAnswer
        let stillWant: StillWant?
    }

    /// The stars chip's new numbers after a tap paid or took back stars (`object` is a `StarsNow`). Today reads it,
    /// so the chip moves on the tap.
    static let starsMoved = Notification.Name("CheckInStore.starsMoved")

    private(set) var days: [CheckInDay] = []
    /// Each row's saved answer.
    private(set) var given: [String: CheckInGiven] = [:]
    /// The answer showing while its tap saves, by row.
    private(set) var saving: [String: CheckInTap] = [:]
    /// A tap that didn't save, by row: its row says "Couldn't save · Try again", which sends it again.
    private(set) var couldntSave: [String: CheckInTap] = [:]
    /// What's picked under a No while it waits for its day (Pick a new day, Did it another day), by row.
    private(set) var waitingForDay: [String: StillWant] = [:]
    /// Days that closed while the sheet was open: their rows go quiet.
    private(set) var closedDays: Set<String> = []
    /// The sheet is showing.
    var shown = false
    /// Always false: nothing waits to be sent. Kept for HomeView's Submit handler.
    let failed = false
    /// The next read that finds something waiting opens the sheet by itself: on opening the app, and each time it
    /// comes back to the front.
    var opensOnNextRead = true
    private let source: any CheckInSource
    /// When the last tap saved. A day all answered settles on a read of Today at least 10 seconds after it
    /// (specs/008-stars-streak, "When a day settles"), so leaving the sheet sooner reads Today again then.
    private(set) var lastSaved: Date?
    /// Goes up as each read starts and as each tap's answer comes back. Only the newest read's answer is kept: an
    /// older one may not have a tap that has saved since (from CodeRabbit).
    private var generation = 0
    /// Taps go one at a time, in the order tapped, so two quick taps on a row end on the second.
    private var last: Task<Void, Never>?

    init(source: any CheckInSource) { self.source = source }

    var rows: [CheckInRow] { days.flatMap(\.rows) }

    /// The answer a row shows: the one saving, else the saved one.
    func shownAnswer(_ row: CheckInRow) -> CheckInAnswer? { saving[row.id]?.answer ?? given[row.id]?.answer }

    /// What a row shows picked under a No: one waiting for its day, the one saving, else the saved one (Skip for a
    /// plain No).
    func shownThen(_ row: CheckInRow) -> StillWant? {
        guard shownAnswer(row) == .no, row.kind == .promise else { return nil }
        if let waiting = waitingForDay[row.id] { return waiting }
        if let tap = saving[row.id] { return tap.then ?? .skip }
        return given[row.id]?.then ?? .skip
    }

    /// Rows with no answer yet, on days still open. A promise to yourself counts here though it may be left blank: the
    /// footer is Back to Today only once every row is answered (specs/008-stars-streak, "Each tap counts").
    var left: Int { rows.filter { given[$0.id] == nil && !closedDays.contains($0.day) }.count }

    /// Nothing left to answer: every row has an answer, or its day closed. The footer is Back to Today.
    var done: Bool { !days.isEmpty && left == 0 && saving.isEmpty }

    /// Every row has an answer ("All answered and saved"); a day that closed with rows unanswered isn't.
    var allAnswered: Bool { done && rows.allSatisfy { given[$0.id] != nil } }

    /// Something was answered: the footer says Saved · Finish later.
    var anySaved: Bool { !given.isEmpty }

    /// Reads what's waiting, with the answers already given. A failed read keeps what was there, and so does one a
    /// newer read or a tap's answer overtook. Rows keep the order they were shown in.
    func read() async {
        generation += 1
        let mine = generation
        guard let waiting = await source.waiting(), mine == generation else { return }
        take(waiting)
        // The read after opening the app decides, even when nothing waits, so a later one never pops the sheet open.
        // A day all answered stays listed until it settles; it doesn't open the sheet (/code-review).
        if opensOnNextRead {
            opensOnNextRead = false
            if left > 0 { shown = true }
        }
        // Nothing waits any more (closed by itself, or settled elsewhere): an open sheet would be empty.
        if days.isEmpty { shown = false }
    }

    private func take(_ waiting: [CheckInDay]) {
        let order = rows.map(\.id)
        days = waiting.map { day in
            var day = day
            day.rows = Self.ordered(day.rows, as: order)
            return day
        }
        given = Dictionary(rows.compactMap { row in row.given.map { (row.id, $0) } }, uniquingKeysWith: { $1 })
        let ids = Set(rows.map(\.id))
        couldntSave = couldntSave.filter { ids.contains($0.key) }
        waitingForDay = waitingForDay.filter { ids.contains($0.key) }
        closedDays = closedDays.filter { day in days.contains { $0.day == day } }
    }

    /// Rows already shown keep their place; new ones go after them, in the server's order.
    private static func ordered(_ rows: [CheckInRow], as order: [String]) -> [CheckInRow] {
        rows.enumerated().sorted { a, b in
            let (x, y) = (order.firstIndex(of: a.element.id), order.firstIndex(of: b.element.id))
            if x != y { return (x ?? .max) < (y ?? .max) }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Yes, No, Move to today or Skip on a row: saved at once. A No on a promise is the plain No; what's under it is
    /// `pick(then:for:)`.
    func pick(_ answer: CheckInAnswer, for row: CheckInRow) {
        // The answer it has already: nothing changes, so a No keeps what's picked under it (/code-review).
        if shownAnswer(row) == answer { return }
        waitingForDay[row.id] = nil
        send(CheckInTap(actionId: UUID().uuidString, row: row, answer: answer, then: nil))
    }

    /// A pick under a No: Skip goes back to the plain No; a pick that needs a day shows the days and waits for one.
    func pick(then: StillWant, for row: CheckInRow) {
        if then.needsDay {
            waitingForDay[row.id] = then
            return
        }
        waitingForDay[row.id] = nil
        let sent: StillWant? = then == .skip ? nil : then
        if saving[row.id] == nil, let now = given[row.id], now.answer == .no, now.then == sent { return }
        send(CheckInTap(actionId: UUID().uuidString, row: row, answer: .no, then: sent))
    }

    /// "Couldn't save · Try again": the same tap again, so it counts once if the first did go in.
    func retry(_ row: CheckInRow) {
        guard let tap = couldntSave[row.id] else { return }
        send(tap)
    }

    private func send(_ tap: CheckInTap) {
        let id = tap.row.id
        guard !closedDays.contains(tap.row.day) else { return }
        couldntSave[id] = nil
        saving[id] = tap
        let before = last
        last = Task {
            await before?.value
            let result = await source.answer(tap)
            // A read that started before this answer came back may not have it.
            generation += 1
            let newest = saving[id] == tap
            if newest { saving[id] = nil }
            switch result {
            case .saved(let answer, let stars, let closed):
                let before = given[id]
                given[id] = answer
                lastSaved = .now
                NotificationCenter.default.post(name: Self.starsMoved, object: stars)
                // A row this answer took away doesn't wait any more.
                for i in days.indices { days[i].rows.removeAll { closed.contains($0.id) && given[$0.id] == nil } }
                // A changed answer can bring back a row the earlier one took away (/code-review).
                if before != nil { await readAgain(tap.row.day) }
            case .failed:
                // A newer tap on the row is on its way; its answer stands.
                if newest { couldntSave[id] = tap }
            case .notWaiting:
                // A read that fails too leaves Try again, so the row never looks untapped with nothing said (Claude's
                // review on #645).
                if !(await readAgain(tap.row.day)), newest { couldntSave[id] = tap }
            }
        }
    }

    /// Reads again after a tap. If `day` no longer waits (settled or closed meanwhile), it stays on the sheet, quiet
    /// ("Monday's check-in closed at 8:40 PM."), until the sheet closes; otherwise the sheet shows what the read says
    /// (a row taken away elsewhere, one brought back). A read that fails or is overtaken changes nothing; false when it
    /// failed.
    @discardableResult private func readAgain(_ day: String) async -> Bool {
        generation += 1
        let mine = generation
        guard let waiting = await source.waiting() else { return false }
        guard mine == generation else { return true }
        if waiting.contains(where: { $0.day == day }) {
            take(waiting)
        } else {
            closedDays.insert(day)
        }
        return true
    }

    /// Back to Today: closes the sheet. Today reads again when this returns nil, which settles the days all answered.
    func submit() async -> [Sent]? {
        shown = false
        return nil
    }

    /// Waits for the taps sent so far to come back.
    func finishTaps() async { await last?.value }

    /// The soonest closing time of the days waiting.
    var closesAt: Date? { days.map(\.closesAt).min() }

    /// "8:40 PM".
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
