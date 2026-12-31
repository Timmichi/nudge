import Foundation
import NudgeUI
import Observation

/// One bubble's changes from its sheet, saved in the background (spec F6, "Edit in place"; Tim's design, 2026-12-16;
/// specs/013-edit-in-place). The sheet shows `shown` and never waits: while anything is unsent or unconfirmed, what's on
/// screen is the truth. A change waits, field by field, until nothing has changed for half a second (the words, details
/// and place until the keyboard goes too), then goes in one save; one save at a time, and what changed while it was
/// out goes once it answers. An answer only sets fields with nothing waiting. Held by `TodayStore`, so a save sent as
/// the sheet closes still lands, and one that fails says so on Today's pill. On a date of a promise that repeats, nothing
/// goes until its card closes, and then a question says for which dates (specs/016-repeats, rule 7).
@MainActor @Observable final class InPlaceEdits {
    /// What a save, or the server's own Undo, came to.
    enum Outcome: Equatable, Sendable {
        /// `changeId`: a moved day's change, which the server's Undo can take back.
        case saved(changeId: String?)
        /// No answer, or none that could be read: it may have saved, so a retry resends it with the same action id.
        case failed
        /// The server's no and its reason (`locked_on_its_day`…): trying again won't change it.
        case refused(String)
    }

    /// The sheet's top line.
    enum Line: Equatable {
        case saved
        case failed
    }

    /// What the sheet shows.
    private(set) var shown: PromiseCalls.Fields
    /// A text field has the keyboard: the words, details and place wait for it to go.
    var typing = false {
        didSet {
            guard typing != oldValue else { return }
            if typing {
                // Undo isn't offered while typing again.
                if line == .saved { line = nil }
            } else {
                // Words emptied out aren't saved: the saved ones come back.
                if shown.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { shown.text = saved.text }
                sendSoon()
            }
        }
    }
    /// "Saved · Undo" or "Couldn't save · Try again"; nil while there's nothing to say.
    private(set) var line: Line?
    /// Why the server said no, in words; nil once anything changes.
    private(set) var refusal: String?
    /// The sheet has closed: a failure from now on goes to Today's pill.
    private(set) var closed = false
    /// The date of a promise that repeats these are for; nil for any other bubble.
    let repeating: PromiseItem?
    /// The promise as its card has it, and everyone the card can name: what shows while a change waits for a
    /// connection. nil for what needs one.
    var card: (promise: PromiseItem, known: [PromiseItem.Friend])?
    /// The changes wait for the question; an answer to the bubble (Did it) takes them along for this date only.
    var asks = false
    /// What's sent is for every date from today on, as picked on the question.
    private(set) var everyDate = false

    /// What the server has, as far as the phone knows.
    private(set) var saved: PromiseCalls.Fields
    /// The save that's out.
    private var sending: PromiseCalls.Fields?
    /// What a save with no answer sent: the server may have it.
    private var unsure: PromiseCalls.Fields?
    /// A move's action id, the same on a resend so it's never two moves; a new one once what's sent changes.
    private var actionId = UUID().uuidString
    /// What the server had before this run of changes, and the saves of the run (a move's change id, or nil).
    private var runStart: PromiseCalls.Fields?
    private var runSaves: [String?] = []
    /// What Undo goes back to while "Saved · Undo" shows, and the move it can ask the server to take back.
    private var undoTo: (fields: PromiseCalls.Fields, move: String?)?
    /// The run that's out is an Undo: it offers no Undo of its own.
    private var undoing = false
    /// Times "Saved · Undo" has shown: its 6 s end only the one they started for.
    private var savedShown = 0
    private var waiting: Task<Void, Never>?
    private var settledWaiters: [CheckedContinuation<Void, Never>] = []

    private let send: (_ actionId: String, _ from: PromiseCalls.Fields, _ to: PromiseCalls.Fields) async -> Outcome
    private let undoMove: (_ changeId: String) async -> Outcome
    private let clock: any Clock<Duration>
    /// A failure or a no once the sheet has closed: Today's pill says so.
    var closedProblem: ((Outcome) -> Void)?
    /// The sheet is closed and nothing is waiting or out: the store lets go of it.
    var done: (() -> Void)?

    /// How long nothing must change before a change goes.
    static let quiet: Duration = .milliseconds(500)

    init(
        _ fields: PromiseCalls.Fields, repeating: PromiseItem? = nil, clock: any Clock<Duration>,
        send: @escaping (String, PromiseCalls.Fields, PromiseCalls.Fields) async -> Outcome,
        undoMove: @escaping (String) async -> Outcome
    ) {
        shown = fields
        saved = fields
        self.repeating = repeating
        self.clock = clock
        self.send = send
        self.undoMove = undoMove
    }

    /// The sheet changed something.
    func change(_ fields: PromiseCalls.Fields) {
        guard fields != shown else { return }
        if runStart == nil { runStart = saved }
        shown = fields
        asks = repeating != nil
        everyDate = false
        refusal = nil
        if line == .saved {
            line = nil
            undoTo = nil
        }
        sendSoon()
    }

    /// The sheet closed: what's waiting goes now.
    func close() {
        asks = false
        closed = true
        typing = false
        sendNow()
        finishIfDone()
    }

    /// The card of a repeating date closed: whether the question comes first. Not with nothing changed, nor for what
    /// is always this date's own: a new day, or times a repeat can't hold.
    func closeToAsk() -> Bool {
        guard asks else { return false }
        closed = true
        typing = false
        return !shown.forEveryDate(from: saved).sameAsSent(saved)
    }

    /// The question's answer: the changes go, for this date or for every date from today on.
    func answer(everyDate: Bool) {
        self.everyDate = everyDate
        close()
    }

    /// The question closed with no answer: the promise stays as it was.
    func drop() {
        guard asks else { return }
        asks = false
        shown = sending ?? saved
        line = nil
        sendNow()
    }

    /// The sheet opened again while a save was still out: its failures show on the sheet again.
    func reopen() { closed = false }

    /// "Couldn't save · Try again", on the sheet or on Today's pill.
    func tryAgain() {
        line = nil
        sendNow()
    }

    /// Sends what's waiting now, and waits until nothing is out: an answer to the bubble (Did it, a roll) goes after it.
    func settle() async {
        while true {
            sendNow()
            guard sending != nil else { return }
            await withCheckedContinuation { settledWaiters.append($0) }
            // It failed or was refused: nothing more goes until something changes.
            guard line != .failed, refusal == nil else { return }
        }
    }

    /// "Saved · Undo": back to before the last run of changes. A run that was one move asks the server to take it
    /// back, so the Kept your word bonus comes back too (2026-12-16); if it's too late for that, it's changed back.
    func undo() {
        guard let undoTo else { return }
        self.undoTo = nil
        line = nil
        undoing = true
        guard let move = undoTo.move else { return putBack(undoTo.fields) }
        // What the move saved: the server's Undo puts back only the parts it changed.
        let moved = saved
        Task {
            switch await undoMove(move) {
            case .saved:
                let undone = { (part: PromiseCalls.Fields.Part) in !undoTo.fields.same(part, as: moved) }
                // Parts changed since the move keep the change; one saved while the Undo was out stays saved.
                shown = shown.taking(undoTo.fields) { undone($0) && !waits($0) }
                saved = saved.taking(undoTo.fields) { undone($0) && saved.same($0, as: moved) }
                undoing = false
                if !shown.taking(saved, where: { typing && $0.typed }).sameAsSent(saved) { sendSoon() }
                wake()
                finishIfDone()
            case .failed, .refused: putBack(undoTo.fields)
            }
        }
    }

    private func putBack(_ fields: PromiseCalls.Fields) {
        runStart = saved
        shown = shown.taking(fields) { !(typing && $0.typed) }
        sendNow()
    }

    /// Whether `part` has a change the server hasn't confirmed: one not yet sent, or being typed.
    private func waits(_ part: PromiseCalls.Fields.Part) -> Bool {
        (typing && part.typed) || !shown.same(part, as: sending ?? saved)
    }

    private func sendSoon() {
        waiting?.cancel()
        waiting = Task { [clock] in
            guard (try? await clock.sleep(for: Self.quiet)) != nil, !Task.isCancelled else { return }
            sendNow()
        }
    }

    /// Sends what's waiting, unless a save is out (its answer sends it) or it waits for the question.
    private func sendNow() {
        waiting?.cancel()
        waiting = nil
        guard sending == nil, !asks else { return }
        // The words being typed stay as the server has them; emptied, they aren't sent.
        var next = shown.taking(saved) { typing && $0.typed }
        if next.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { next.text = saved.text }
        // What the server may have: as saved, or as a save with no answer left it where the screen has since gone back.
        let base = unsure.map { unsure in
            saved.taking(unsure) { !unsure.same($0, as: saved) && next.same($0, as: saved) }
        }
        guard !next.sameAsSent(base ?? saved) else {
            unsure = nil
            finishRun()
            return finishIfDone()
        }
        if let unsure, unsure != next { actionId = UUID().uuidString }
        if line == .failed { line = nil }
        sending = next
        Task {
            let outcome = await send(actionId, base ?? saved, next)
            answered(next, outcome)
        }
    }

    private func answered(_ sent: PromiseCalls.Fields, _ outcome: Outcome) {
        sending = nil
        switch outcome {
        case .saved(let changeId):
            unsure = nil
            actionId = UUID().uuidString
            saved = sent.trimmed
            // The reminder has it now.
            saved.remind = RemindChange()
            runSaves.append(changeId)
            // Only fields with nothing changed since take the server's values.
            shown = shown.taking(saved) { !(typing && $0.typed) && shown.same($0, as: sent) }
            // What changed while it was out goes after the same half second; with nothing waiting, the run is done.
            if shown.taking(saved, where: { typing && $0.typed }).sameAsSent(saved) {
                finishRun()
            } else if closed {
                sendNow()
            } else {
                sendSoon()
            }
        case .failed:
            unsure = sent
            line = .failed
            if closed { closedProblem?(outcome) }
        case .refused(let reason):
            refusal = Self.why(reason)
            // Before the fields go back, so it still sees the day that was picked.
            if closed { closedProblem?(outcome) }
            // What the server said no to goes back to what it has, so the next change doesn't carry it again; a new
            // action id, as the server answers the same one the same way.
            shown = shown.taking(saved) { !sent.same($0, as: saved) && shown.same($0, as: sent) }
            actionId = UUID().uuidString
        }
        wake()
        finishIfDone()
    }

    /// Nothing waits or is out: the run is saved, with "Saved · Undo" for 6 s (not while typing).
    private func finishRun() {
        // Words being typed still wait: the run goes on until they're saved.
        guard !PromiseCalls.Fields.Part.allCases.contains(where: { typing && $0.typed && !shown.same($0, as: saved) })
        else { return }
        let start = runStart
        let saves = runSaves
        let wasUndo = undoing
        runStart = nil
        runSaves = []
        undoing = false
        // Nor on a repeating date, opened again while its save was out: Undo would put back that date alone.
        guard let start, !saves.isEmpty, !wasUndo, !typing, repeating == nil else { return }
        undoTo = (start, saves.count == 1 ? saves[0] : nil)
        line = .saved
        savedShown += 1
        let shownNow = savedShown
        Task { [clock] in
            guard (try? await clock.sleep(for: NudgeMotion.undoWindow)) != nil, !Task.isCancelled else { return }
            if line == .saved, savedShown == shownNow {
                line = nil
                undoTo = nil
            }
        }
    }

    private func wake() {
        let waiters = settledWaiters
        settledWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    private func finishIfDone() {
        guard closed, sending == nil, waiting == nil, line != .failed else { return }
        done?()
    }

    /// The server's no, in words.
    nonisolated static func why(_ reason: String) -> String {
        switch reason {
        case "locked_on_its_day": "It's its day now, so the day can't change."
        case "past_day": "That day has passed. Pick another."
        case "not_open": "Couldn't save that. It was already answered."
        case "pings_out_of_reach": "It can only remind you on its day or up to 7 days before. Pick another time."
        case "same_rule_day": "Another date of it is on that day. Pick another."
        default: "Couldn't save that."
        }
    }
}

extension PromiseCalls.Fields {
    /// The parts a sheet changes, each saved on its own terms.
    enum Part: CaseIterable {
        case text, details, countsAs, day, time, place, friends, remind

        /// Typed: it waits for the keyboard to go.
        var typed: Bool { self == .text || self == .details || self == .place }
    }

    func same(_ part: Part, as other: Self) -> Bool {
        switch part {
        case .text: text == other.text
        case .details: details == other.details
        case .countsAs: countsAs == other.countsAs
        case .day: day == other.day
        case .time: time == other.time && partOfDay == other.partOfDay
        case .place: place == other.place
        case .friends: friendIds == other.friendIds
        case .remind: remind == other.remind
        }
    }

    /// These fields with `other`'s value for each part `take` picks.
    func taking(_ other: Self, where take: (Part) -> Bool) -> Self {
        var fields = self
        for part in Part.allCases where take(part) {
            switch part {
            case .text: fields.text = other.text
            case .details: fields.details = other.details
            case .countsAs: fields.countsAs = other.countsAs
            case .day: fields.day = other.day
            case .time: (fields.time, fields.partOfDay) = (other.time, other.partOfDay)
            case .place: fields.place = other.place
            case .friends: fields.friendIds = other.friendIds
            case .remind: fields.remind = other.remind
            }
        }
        return fields
    }

    /// As the server keeps them: the words trimmed.
    var trimmed: Self {
        var fields = self
        fields.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        fields.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        fields.place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        return fields
    }
}

extension InPlaceEdits {
    /// The sheet's "Saved · Undo" or "Couldn't save · Try again".
    var saveLine: SheetSaveLine? {
        switch line {
        case .saved: .saved { self.undo() }
        case .failed: .failed { self.tryAgain() }
        case nil: nil
        }
    }
}
