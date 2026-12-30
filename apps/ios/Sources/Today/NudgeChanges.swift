import Foundation
import NudgeUI

/// Changing a nudge's idea (specs/006-nudges, flow 4): your own words, saved; it stays a nudge, in your words.
extension TodayStore {
    /// Saves your own words on a nudge (What, Details, Counts as), from its sheet in place (specs/013-edit-in-place).
    /// Once saved, the nudge shows as the server now has it, before Today is read again.
    func change(_ id: String, actionId: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields) async
        -> InPlaceEdits.Outcome
    {
        let answer = await Saving.send("Change", pause: retryPause, clock: clock) { [api] in
            await PromiseCalls.changed(api, id: id, actionId: actionId, from: before, to: after)
        }
        // The nudge as the server now has it (newer words from elsewhere included, and the stars its kind is worth).
        if case .saved(let saved) = answer {
            let bubble = saved.bubble
            show(
                id,
                words: .init(
                    text: bubble.text, details: bubble.details,
                    countsAs: CountsAs(rawValue: bubble.countsAs.rawValue) ?? after.countsAs, stars: bubble.stars,
                    yours: bubble.text != before.text || serverBoard?.item(id)?.nudge?.yours == true))
        }
        await load()
        let outcome: InPlaceEdits.Outcome =
            switch answer {
            case .saved: .saved(changeId: nil)
            // An answer that couldn't be read may well have saved: Today, read again, says whether it did.
            case .refused(Saving.unreadable): shows(id, before, after) ? .saved(changeId: nil) : .failed
            case .refused(let reason): .refused(reason)
            case .failed: .failed
            }
        if case .saved = outcome, (before.text, before.details) != (after.text, after.details) { dropDrafts(of: id) }
        return outcome
    }

    /// Saves a change to a promise from its sheet in place; Today and Coming up read again once it's saved. With its
    /// `card`, a change with no answer is kept on this phone and shows as saved; it goes out before Today is next read.
    func changePromise(
        _ id: String, actionId: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields,
        card: (promise: PromiseItem, known: [PromiseItem.Friend])? = nil
    ) async -> InPlaceEdits.Outcome {
        let change = card.map { card in
            WaitingChange(
                id: actionId, bubbleId: id,
                what: .change(
                    from: card.promise.with(before, known: card.known), to: card.promise.with(after, known: card.known)),
                madeAt: .now)
        }
        var answer: Saving.Answer<Operations.changePromise.Output.Ok.Body.jsonPayload>
        if let change, await startWaiting(change) {
            answer = .failed(neverLeft: true)
        } else {
            answer = await Saving.send("Change", pause: retryPause, clock: clock) { [api] in
                await PromiseCalls.changed(
                    api, id: id, actionId: actionId, from: before, to: after, madeAt: change?.madeAt)
            }
        }
        if let change {
            answer = answer.waitingForSignIn
            if stillWaits(change, after: answer) { return .saved(changeId: nil) }
        }
        await readAgain(after: answer)
        switch answer {
        case .saved(let changed):
            // A move moves its reminder's pings (spec 7): the card's Remind me row shows them, wherever it moved to.
            if let reminder = changed.bubble.reminder { promiseReminders[id] = ReminderCalls.item(reminder.value1) }
            return .saved(changeId: changed.changeId)
        // It may well have saved: a retry resends it with the same action id, which the server answers as saved.
        case .refused(Saving.unreadable), .failed: return .failed
        case .refused(let reason): return .refused(reason)
        }
    }

    /// The server's own Undo of a move saved in place, so the Kept your word bonus comes back (2026-12-16).
    func undoMove(_ id: String, changeId: String) async -> InPlaceEdits.Outcome {
        let answer = await Saving.send("Undo", pause: retryPause, clock: clock) { [api] in
            await PromiseCalls.undo(api, id: id, changeId: changeId)
        }
        await readAgain(after: answer)
        switch answer {
        case .saved:
            // The server put the old pings back: the move's answer no longer holds.
            promiseReminders[id] = nil
            return .saved(changeId: nil)
        case .refused(let reason): return .refused(reason)
        case .failed: return .failed
        }
    }

    /// Today, and Coming up where a promise for a later day shows, read again after a save that may have gone through.
    func readAgain<Value>(after answer: Saving.Answer<Value>) async {
        if case .failed = answer { return }
        await load()
        if let afterSave { Task { await afterSave() } }
    }

    /// A bubble's changes in place, made the first time its sheet changes something; held while a save is out.
    /// `repeating`: the promise, when it's a date of one that repeats.
    func editing(_ id: String, promise: Bool, from fields: PromiseCalls.Fields, repeating: PromiseItem? = nil)
        -> InPlaceEdits
    {
        if let edits = inPlace[id] { return edits }
        let edits = InPlaceEdits(fields, repeating: repeating, clock: clock) { [weak self] actionId, before, after in
            guard let self else { return .failed }
            if let repeats = repeating?.repeats {
                let every = self.inPlace[id]?.everyDate == true ? repeats.regularId : nil
                return await self.changeDate(id, every: every, actionId: actionId, from: before, to: after)
            }
            return promise
                ? await self.changePromise(
                    id, actionId: actionId, from: before, to: after, card: self.inPlace[id]?.card)
                : await self.change(id, actionId: actionId, from: before, to: after)
        } undoMove: { [weak self] changeId in
            await self?.undoMove(id, changeId: changeId) ?? .failed
        }
        edits.closedProblem = { [weak self, weak edits] outcome in
            guard let self, let edits else { return }
            if case .refused("same_rule_day") = outcome, self.saysDayTaken(edits) { return }
            if case .refused(let reason) = outcome {
                self.show(.note("Couldn't save your change", detail: InPlaceEdits.why(reason), sentence: true))
            } else {
                self.couldntSave(edits, of: id)
            }
        }
        edits.done = { [weak self, weak edits] in
            if let self, self.inPlace[id] === edits { self.inPlace[id] = nil }
        }
        inPlace[id] = edits
        return edits
    }

    /// Whether Today, as the server sent it, has the nudge with what the save changed (trimmed, as sent); the rest may
    /// have changed elsewhere. Promised meanwhile, it may already show as a promise here, or be gone.
    private func shows(_ id: String, _ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields) -> Bool {
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let item = serverBoard?.item(id) else { return false }
        return (trim(after.text) == trim(before.text) || item.title == trim(after.text))
            && (trim(after.details) == trim(before.details) || item.nudge?.details == trim(after.details))
            && (after.countsAs == before.countsAs || item.countsAs == after.countsAs)
    }
}

extension TodayBoard {
    /// A nudge's idea as saved: your words, or a roll's (with the rolls it leaves).
    struct Words: Equatable, Sendable {
        let text: String
        let details: String
        let countsAs: CountsAs
        var stars: Int?
        var yours = true
        var rerollsLeft: Int?
    }

    /// Today's open bubble with this id.
    func item(_ id: String) -> Item? { days.first?.open.first { $0.id == id } }

    /// This board with one nudge's words changed.
    func with(_ id: String, _ words: Words) -> TodayBoard {
        changing(id) { item, nudge in
            var changed = item
            changed.title = words.text
            changed.countsAs = words.countsAs
            if let stars = words.stars { changed.stars = stars }
            changed.nudge = Nudge(
                details: words.details, day: nudge.day, yours: words.yours,
                rerollsLeft: words.rerollsLeft ?? nudge.rerollsLeft)
            // The server's own line has the old words in it.
            changed.shortSentence = nil
            return changed
        }
    }

    /// This board with one nudge as the promise it becomes, where it sits: `made` once the server has made it. Until
    /// then it has no card, so there's nothing to open or answer.
    func promising(_ id: String, _ sent: PromiseCalls.Fields, made: PromiseItem?) -> TodayBoard {
        changing(id) { item, _ in
            Item(
                id: id, kind: .promise, label: "Promise", title: made?.text ?? sent.text, line: nil, stars: item.stars,
                countsAs: made?.countsAs ?? sent.countsAs, friends: item.friends, promise: made,
                renewsRhythmFor: item.renewsRhythmFor)
        }
    }

    /// This board with a promise made on this phone last on its day, or on today once that has passed. As it is when
    /// it's there already, or when its day is further off than the strip.
    /// `was`: the bubble it had, when it's a change, and `at` its place when that stays.
    func adding(_ made: PromiseItem, was: Item? = nil, at place: Int? = nil) -> TodayBoard {
        guard promise(made.id) == nil, let today = days.first?.date,
            let at = days.firstIndex(where: { $0.date == max(made.day, today) })
        else { return self }
        let item = Item(
            id: made.id, kind: .promise,
            // The server's own label can say more ("2 days late").
            label: was.flatMap { $0.promise?.label == made.label ? $0.label : nil } ?? made.label, title: made.text,
            line: was?.line,
            stars: was.flatMap { $0.countsAs == made.countsAs ? $0.stars : nil } ?? made.countsAs.stars,
            countsAs: made.countsAs,
            friends: made.openFriends.map { Friend(id: $0.id, shortName: $0.shortName, contactId: $0.contactId) },
            promise: made, renewsRhythmFor: was?.renewsRhythmFor.filter(made.openFriends.map(\.id).contains) ?? [],
            daysLate: was?.daysLate, doneFrom: was?.doneFrom)
        var board = self
        board.days[at] = days[at].with(item, at: place ?? days[at].open.endIndex)
        return board
    }

    /// Which day a bubble is on, and where.
    private func place(of id: String) -> (day: Int, at: Int)? {
        for (day, one) in days.enumerated() {
            if let at = one.open.firstIndex(where: { $0.id == id }) { return (day, at) }
        }
        return nil
    }

    /// This board with a bubble answered here, counted as the server will: done, it's today's; anything else is off
    /// its day.
    func answered(_ id: String, doneToday: Bool) -> TodayBoard {
        guard let (day, at) = place(of: id) else { return hiding([id]) }
        var board = self
        board.days[day] = days[day].without(at)
        if doneToday { board.days[0] = board.days[0].with(days[day].open[at], at: nil) }
        return board
    }

    /// This board with a promise as changed here: where it was, or last on its new day. One that isn't on this board
    /// is added when its day is.
    func changing(to promise: PromiseItem) -> TodayBoard {
        guard let (day, at) = place(of: promise.id) else { return adding(promise) }
        let old = days[day].open[at]
        var board = self
        board.days[day] = days[day].without(at)
        return board.adding(promise, was: old, at: old.promise?.day == promise.day ? at : nil)
    }

    /// This board with `id` changed, while it's still a nudge.
    private func changing(_ id: String, _ change: (Item, Nudge) -> Item) -> TodayBoard {
        var board = self
        board.days = days.map { day in
            Day(
                date: day.date, name: day.name,
                open: day.open.map { item in
                    guard item.id == id, let nudge = item.nudge else { return item }
                    return change(item, nudge)
                }, faces: day.faces, done: day.done, total: day.total)
        }
        return board
    }
}

extension TodayStore {
    /// The renewed rhythm's line, once the done pill's Undo is gone (never over it, so at most two pills: the done
    /// pill and Kept your word), for 3 s (specs/006-nudges, decision 3); not after an Undo, which took the renewal
    /// back, nor when another pill has taken its place, nor once you've left Today (`leftToday`).
    ///
    /// When the rhythm nudge that floated off had your own words, the line is the top of a sheet instead, asking once
    /// "Still want to do this?" (the final Sheet/rhythm-kept · still want to?); with another sheet open, just the line.
    ///
    /// An earlier day that moved the flame says that instead (`flame`): what it goes to is what you logged it for.
    func showRenewed(
        _ renewed: [PromiseCalls.Renewed], stillWant: PromiseCalls.StillWant? = nil, flame: Int? = nil
    ) {
        guard onToday, let words = Self.renewedWords(renewed, flame: flame) else { return }
        let undone = undos
        let shown = pillsShown
        renewing = Task {
            do { try await clock.sleep(for: NudgeMotion.undoWindow) } catch { return }
            guard !Task.isCancelled, undos == undone, pillsShown == shown else { return }
            if let stillWant, sheet == nil, let friend = renewed.first(where: { $0.friendId == stillWant.friendId }) {
                let contactId = board?.days.lazy.flatMap(\.faces).first { $0.friendID == friend.friendId }?.contactId
                sheet = .stillWantNudge(
                    StillWantNudge(
                        bubbleId: stillWant.bubbleId, renewed: words, text: stillWant.text,
                        friend: PromiseItem.Friend(
                            id: friend.friendId, shortName: friend.name, contactId: contactId, state: "open")))
            } else {
                show(.renewed(words), shownFor: .seconds(3))
            }
        }
    }

    /// Today closed (another tab): a renewed rhythm's line still waiting isn't shown (the spec: "leaving Today first
    /// skips it").
    func leftToday() {
        onToday = false
        renewing?.cancel()
    }

    /// "Caught up with Noah · next due Dec 16"; for two or more, "Caught up with Noah & Sam".
    /// After an earlier day that moved the flame, "Your flame is at 23 · Leo is due Jan 13".
    nonisolated static func renewedWords(_ renewed: [PromiseCalls.Renewed], flame: Int? = nil) -> String? {
        if let flame {
            let due = renewed.first.flatMap { friend in
                friend.nextDueOn.map {
                    " · \(plainName(friend.name)) is due \(LocalDay.words($0, .dateTime.month(.abbreviated).day()))"
                }
            }
            return "Your flame is at \(flame)\(due ?? "")"
        }
        guard let first = renewed.first else { return nil }
        if renewed.count > 1 {
            return "Caught up with \(PromiseItem.joined(renewed.map { plainName($0.name) }))"
        }
        guard let next = first.nextDueOn else { return "Caught up with \(plainName(first.name))" }
        return
            "Caught up with \(plainName(first.name)) · next due \(LocalDay.words(next, .dateTime.month(.abbreviated).day()))"
    }
}

extension TodayBoard.Day {
    /// With one more bubble at `place`, or one more done when that's nil.
    fileprivate func with(_ item: TodayBoard.Item, at place: Int?) -> Self {
        var open = open
        if let place { open.insert(item, at: place) }
        var faces = faces
        for friend in item.friends {
            let face = faces.firstIndex { $0.friendID == friend.id }
            let one = Face(
                friendID: friend.id, name: face.map { faces[$0].name } ?? friend.shortName, contactId: friend.contactId,
                count: (face.map { faces[$0].count } ?? 0) + 1)
            if let face { faces[face] = one } else { faces.append(one) }
        }
        return Self(
            date: date, name: name, open: open, faces: faces, done: done + (place == nil ? 1 : 0), total: total + 1)
    }

    /// Less the open bubble at `place`: off the count and its friends' faces.
    fileprivate func without(_ place: Int) -> Self {
        var open = open
        let item = open.remove(at: place)
        let faces = faces.compactMap { face in
            guard item.friends.contains(where: { $0.id == face.friendID }) else { return face }
            guard face.count > 1 else { return nil }
            return Face(friendID: face.friendID, name: face.name, contactId: face.contactId, count: face.count - 1)
        }
        return Self(
            date: date, name: name, open: open, faces: faces, done: done, total: total - (item.counts ? 1 : 0))
    }
}
