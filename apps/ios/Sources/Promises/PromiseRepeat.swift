import NudgeUI

extension TodayStore {
    /// ✓ on the tray: `promise` starts to repeat, or its repeat changes, for every date with nothing asked (rule 7).
    /// - Parameter actionId: the same for each try from one card, so it's never made twice.
    /// - Returns: what went wrong; nil once it's saved.
    func saveRepeat(_ pick: RepeatPick, startsOn: String, of promise: PromiseItem, actionId: String) async -> String? {
        let held = inPlace[promise.id]
        // The repeat takes the promise's words and time, so what's on its way goes first. A repeating date's changes
        // wait for their own question.
        if let held, !held.shown.sameAsSent(held.saved) {
            await held.settle()
            if held.refusal != nil || held.line == .failed { return held.refusal ?? Self.tryAgain }
        }
        let sent = pick.sent(from: startsOn)
        let change = { [api, retryPause, clock] (id: String) in
            await Saving.send("Change a repeat", pause: retryPause, clock: clock) {
                await RegularCalls.send(api, id: id, .init(_repeat: .init(value1: sent)))
            }
        }
        var answer: Saving.Answer<Components.Schemas.Regular>
        if let repeats = promise.repeats {
            answer = await change(repeats.regularId)
        } else {
            let fields = held?.saved ?? .init(promise)
            let reminder = PromiseRemindMe.shown(
                onToday: promises.first { $0.id == promise.id }, saved: promiseReminders[promise.id], opened: promise)
            // One already sent goes with them, unless a repeat can't hold it, as after a move: the row doesn't show it.
            let pings = reminder.flatMap {
                RemindChange(pings: $0.pings).forEveryDate(fields.day)
                    ?? RemindChange(pings: PromiseRemindMe.toCome($0)).forEveryDate(fields.day)
            }
            if reminder?.on == true, pings == nil { return InPlaceEdits.why("pings_out_of_reach") }
            // With none left (its only one was before now), its dates get the usual ones.
            let kept = pings?.isEmpty == true ? nil : pings
            let remind = reminder.map { reminder in
                RegularCalls.New.remindPayload(
                    on: reminder.on, pings: kept?.map { .init(daysBefore: $0.daysBefore, time: $0.time) })
            }
            answer = await Saving.send("Repeat a promise", pause: retryPause, clock: clock) { [api] in
                await RegularCalls.make(
                    api, actionId: actionId, fields, repeats: sent, remind: remind, fromBubbleId: promise.id)
            }
            // An earlier try with no answer had made it, as picked then.
            if case .saved(let made) = answer, RepeatPick(made._repeat) != pick { answer = await change(made.id) }
        }
        switch answer {
        case .saved(let regular):
            await nowRepeats(promise, as: regular)
            return nil
        case .refused(Saving.unreadable), .failed: return Self.tryAgain
        case .refused(let reason): return InPlaceEdits.why(reason)
        }
    }

    private static let tryAgain = "Couldn't save · Try again"

    /// Reads what the repeat made, and gives the card its date as it now is. The new repeat may not name that date:
    /// then it's gone, and the card closes.
    private func nowRepeats(_ promise: PromiseItem, as regular: Components.Schemas.Regular) async {
        let id = promise.id
        promiseReminders[id] = nil
        await readAgain(after: .saved(regular))
        let plans = await PromiseCalls.comingUp(api)
        if !plans.repeats.isEmpty { repeats = plans.repeats }
        // Another sheet took its place meanwhile.
        guard sheet?.editing == id else { return }
        let held = inPlace.removeValue(forKey: id)
        let made = promises.first { $0.id == id } ?? plans.days.values.joined().first { $0.id == id }
        let fields = made.map { .init($0) } ?? held?.saved ?? PromiseCalls.Fields(promise)
        var now = made ?? promise
        now.repeats = .init(words: regular.words, regularId: regular.id)
        // Not listed because Coming up couldn't be read, or because it isn't made yet: it's still there.
        let stays = made != nil || plans.repeats[regular.id] == nil || (now.isNotMade && regular.next == now.day)
        // What the card held can then only be for every date.
        if !stays { now.id = regular.id }
        if stays || held?.asks == true {
            let edits = editing(now.id, promise: true, from: fields, repeating: now)
            if let held { edits.change(fields.taking(held.shown) { !held.shown.same($0, as: held.saved) }) }
            if !stays { edits.answer(everyDate: true) }
        }
        guard !stays else { return }
        sheet = nil
        show(.note("Repeat changed", detail: regular.words))
    }
}
