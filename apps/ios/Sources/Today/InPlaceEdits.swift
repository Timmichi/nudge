import Foundation
import NudgeUI
import Observation

/// One bubble's changes from its sheet, saved in the background (spec F6, "Edit in place"; Tim's design, 2026-12-16;
/// specs/013-edit-in-place). The sheet shows `shown` and never waits: while anything is unsent or unconfirmed, what's on
/// screen is the truth. A change waits, field by field, until nothing has changed for half a second (the words, details
/// and place until the keyboard goes too), then goes in one save; one save at a time, and what changed while it was
/// out goes once it answers. An answer only sets fields with nothing waiting.
@MainActor @Observable final class InPlaceEdits {
    /// What a save came to.
    enum Outcome: Equatable, Sendable {
        /// `changeId`: a moved day's change.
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
                if line == .saved { line = nil }
            } else {
                // Words emptied out aren't saved: the saved ones come back.
                if shown.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { shown.text = saved.text }
                sendSoon()
            }
        }
    }
    /// "Saved" or "Couldn't save · Try again"; nil while there's nothing to say.
    private(set) var line: Line?
    /// Why the server said no, in words; nil once anything changes.
    private(set) var refusal: String?

    /// What the server has, as far as the phone knows.
    private(set) var saved: PromiseCalls.Fields
    /// The save that's out.
    private var sending: PromiseCalls.Fields?
    /// What a save with no answer sent: the server may have it.
    private var unsure: PromiseCalls.Fields?
    /// A move's action id, the same on a resend so it's never two moves; a new one once what's sent changes.
    private var actionId = UUID().uuidString
    /// A save went through since "Saved" last showed.
    private var savedSome = false
    /// Times "Saved" has shown: its 6 s end only the one they started for.
    private var savedShown = 0
    private var waiting: Task<Void, Never>?
    private var settledWaiters: [CheckedContinuation<Void, Never>] = []

    private let send: (_ actionId: String, _ from: PromiseCalls.Fields, _ to: PromiseCalls.Fields) async -> Outcome
    private let clock: any Clock<Duration>

    /// How long nothing must change before a change goes.
    static let quiet: Duration = .milliseconds(500)

    init(
        _ fields: PromiseCalls.Fields, clock: any Clock<Duration>,
        send: @escaping (String, PromiseCalls.Fields, PromiseCalls.Fields) async -> Outcome
    ) {
        shown = fields
        saved = fields
        self.clock = clock
        self.send = send
    }

    /// The sheet changed something.
    func change(_ fields: PromiseCalls.Fields) {
        guard fields != shown else { return }
        shown = fields
        refusal = nil
        if line == .saved { line = nil }
        sendSoon()
    }

    /// "Couldn't save · Try again".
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

    private func sendSoon() {
        waiting?.cancel()
        waiting = Task { [clock] in
            guard (try? await clock.sleep(for: Self.quiet)) != nil, !Task.isCancelled else { return }
            sendNow()
        }
    }

    /// Sends what's waiting, unless a save is out (its answer sends it).
    private func sendNow() {
        waiting?.cancel()
        waiting = nil
        guard sending == nil else { return }
        // The words being typed stay as the server has them; emptied, they aren't sent.
        var next = shown.taking(saved) { typing && $0.typed }
        if next.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { next.text = saved.text }
        // What the server may have: as saved, or as a save with no answer left it where the screen has since gone back.
        let base = unsure.map { unsure in
            saved.taking(unsure) { !unsure.same($0, as: saved) && next.same($0, as: saved) }
        }
        guard !next.sameAsSent(base ?? saved) else {
            unsure = nil
            return finishRun()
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
        case .saved:
            unsure = nil
            actionId = UUID().uuidString
            saved = sent.trimmed
            savedSome = true
            // Only fields with nothing changed since take the server's values.
            shown = shown.taking(saved) { !(typing && $0.typed) && shown.same($0, as: sent) }
            // What changed while it was out goes after the same half second; with nothing waiting, the run is done.
            if shown.taking(saved, where: { typing && $0.typed }).sameAsSent(saved) {
                finishRun()
            } else {
                sendSoon()
            }
        case .failed:
            unsure = sent
            line = .failed
        case .refused(let reason):
            refusal = Self.why(reason)
        }
        wake()
    }

    /// Nothing waits or is out: what changed is saved, with "Saved" for 6 s (not while typing).
    private func finishRun() {
        // Words being typed still wait: the run goes on until they're saved.
        guard !PromiseCalls.Fields.Part.allCases.contains(where: { typing && $0.typed && !shown.same($0, as: saved) })
        else { return }
        guard savedSome, !typing else { return }
        savedSome = false
        line = .saved
        savedShown += 1
        let shownNow = savedShown
        Task { [clock] in
            guard (try? await clock.sleep(for: NudgeMotion.undoWindow)) != nil, !Task.isCancelled else { return }
            if line == .saved, savedShown == shownNow { line = nil }
        }
    }

    private func wake() {
        let waiters = settledWaiters
        settledWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// The server's no, in words.
    static func why(_ reason: String) -> String {
        switch reason {
        case "locked_on_its_day": "It's its day now, so the day can't change."
        case "past_day": "That day has passed. Pick another."
        case "past_due_day": "That's after the due day. Pick an earlier day to keep the rhythm."
        case "not_open": "Couldn't save that. It was already answered."
        default: "Couldn't save that."
        }
    }
}

extension PromiseCalls.Fields {
    /// The parts a sheet changes, each saved on its own terms.
    enum Part: CaseIterable {
        case text, details, countsAs, day, time, place, friends

        /// Typed: it waits for the keyboard to go.
        var typed: Bool { self == .text || self == .details || self == .place }
    }

    func same(_ part: Part, as other: Self) -> Bool {
        switch part {
        case .text: text == other.text
        case .details: details == other.details
        case .countsAs: countsAs == other.countsAs
        case .day: day == other.day
        case .time: time == other.time
        case .place: place == other.place
        case .friends: friendIds == other.friendIds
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
            case .time: fields.time = other.time
            case .place: fields.place = other.place
            case .friends: fields.friendIds = other.friendIds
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
