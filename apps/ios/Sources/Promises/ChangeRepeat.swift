import NudgeUI
import SwiftUI

/// "Move Gym to 7 PM?": its answer sends the card's changes; Cancel, or swiping it away, drops them.
struct ChangeRepeatSheet: View {
    let promise: PromiseItem
    let question: RepeatQuestion
    let store: TodayStore

    var body: some View {
        NudgeSheet(title: question.title, message: question.message) {
            VStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton(question.justThis.title, detail: question.justThis.detail, kind: .choice) {
                    answer(everyDate: false)
                }
                NudgeButton(question.everyDate.title, detail: question.everyDate.detail, kind: .choice) {
                    answer(everyDate: true)
                }
                NudgeButton("Cancel", kind: .quiet) { store.sheet = nil }
            }
        }
    }

    private func answer(everyDate: Bool) {
        store.inPlace[promise.id]?.answer(everyDate: everyDate)
        store.sheet = nil
    }
}

/// "Gym with Priya is already on Tue Dec 29": the date can't move there (specs/016-repeats, "Smaller rules"), but it
/// can be skipped, at no cost. Only ever before its day: on its day the day is locked.
struct DayTakenSheet: View {
    let promise: PromiseItem
    let day: String
    let store: TodayStore

    var body: some View {
        NudgeSheet(
            title: "\(promise.sentence ?? promise.text) is already on \(RepeatQuestion.day(day))",
            message:
                "This one stays on \(RepeatQuestion.day(promise.day)). You can skip it instead, and nothing counts "
                + "against you."
        ) {
            VStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton("Skip this one", kind: .choice) { store.skipInstead(promise) }
                NudgeButton("Keep it", kind: .quiet) { store.sheet = nil }
            }
        }
    }
}

extension TodayStore {
    /// A promise's card closed, or another sheet took its place: its changes go. A repeating date's ask first, unless
    /// an answer or another sheet took the card's place: then they go for this date only.
    func closeCard(_ id: String) {
        guard let edits = inPlace[id] else { return }
        // A change to a date not made yet can only mean every date, so there's nothing to ask.
        if edits.repeating?.isNotMade == true { return edits.answer(everyDate: true) }
        guard sheet == nil, edits.closeToAsk(), let promise = edits.repeating, let repeats = promise.repeats,
            let today = board?.days.first?.date
        else { return edits.close() }
        let question = RepeatQuestion(
            promise, repeats, from: edits.saved, to: edits.shown.forEveryDate(from: edits.saved),
            rule: self.repeats[repeats.regularId], today: today,
            todayHasOne: todayStays(promise))
        // Once the card's own sheet has closed: SwiftUI drops a sheet set while its binding is being cleared.
        Task { if sheet == nil { sheet = .changeRepeat(promise, question) } else { edits.close() } }
    }

    /// "Skip this one": the card's own Call it off, so left open past midnight it warns first. You wanted it on another
    /// day, so it doesn't ask "Still want to?" after.
    func skipInstead(_ promise: PromiseItem) {
        guard let today = board?.days.first?.date else {
            sheet = nil
            return
        }
        startCallOff(promise, today: today, stillWant: false)
    }

    /// A date couldn't move onto a day another date of its repeat has: whether the sheet that says so opened. Not over
    /// another sheet, nor while an answer to the promise is on its way.
    func saysDayTaken(_ edits: InPlaceEdits) -> Bool {
        guard sheet == nil, let promise = edits.repeating, !saving.contains(promise.id) else { return false }
        sheet = .dayTaken(promise, day: edits.shown.day)
        return true
    }

    /// Saves a repeating date's changes: for every date from today on when `every` has the repeat's id, else for this
    /// one. A new day is always this date's own, and goes after the rest, so a day that's taken loses none of it. This
    /// date's own Remind me goes last, also when the repeat's changed: a new time or day moves its pings, and the server
    /// leaves a date as it is when its repeat already had that switch and those pings.
    func changeDate(
        _ id: String, every regularId: String?, actionId: String, from before: PromiseCalls.Fields,
        to after: PromiseCalls.Fields
    ) async -> InPlaceEdits.Outcome {
        var rest = after.forEveryDate(from: before)
        if regularId == nil { rest.remind = before.remind }
        if !rest.sameAsSent(before) {
            let outcome =
                if let regularId {
                    await changeRule(regularId, of: id, from: before, to: rest)
                } else {
                    await changePromise(id, actionId: actionId, from: before, to: rest)
                }
            guard case .saved = outcome else { return outcome }
        }
        // Not made yet: there's no date with a day or a Remind me of its own.
        if regularId == id {
            return after.remindsTooEarly(from: before) ? .refused("pings_out_of_reach") : .saved(changeId: nil)
        }
        var moved = InPlaceEdits.Outcome.saved(changeId: nil)
        if after.day != before.day {
            moved = await changePromise(id, actionId: actionId, from: rest, to: after)
            if case .failed = moved { return moved }
            if case .saved = moved { rest.day = after.day }
        }
        var own = after.remind
        own.pings = own.pings.map { RemindChange.moved($0, from: before, to: rest) }
        let reminded = await changeReminder(of: id, to: own, inPlace[id]?.repeating?.reminder)
        if case .refused = moved { return moved }
        return reminded
    }

    private func changeRule(
        _ regularId: String, of id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields
    ) async -> InPlaceEdits.Outcome {
        // With pings goes the switch as shown, also one that didn't change.
        let on =
            (promiseReminders[id] ?? inPlace[id]?.repeating?.reminder)
            .map { after.remind.shown(on: $0, from: before, to: after).on } ?? after.remind.on ?? true
        let remind = after.pingsForEveryDate(from: before).map { RegularCalls.Change.remindPayload(on: on, pings: $0) }
        let answer = await Saving.send("Change every date", pause: retryPause, clock: clock) { [api] in
            await RegularCalls.change(api, id: regularId, from: before, to: after, remind: remind)
        }
        // A new time moves the date's own pings too: what an earlier save answered no longer holds.
        if case .saved = answer { promiseReminders[id] = nil }
        await readAgain(after: answer)
        return Self.outcome(answer)
    }

    static func outcome<Value>(_ answer: Saving.Answer<Value>) -> InPlaceEdits.Outcome {
        switch answer {
        case .saved: return .saved(changeId: nil)
        case .refused(Saving.unreadable), .failed: return .failed
        case .refused(let reason): return .refused(reason)
        }
    }
}
