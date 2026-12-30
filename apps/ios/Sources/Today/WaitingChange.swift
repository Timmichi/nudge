import Foundation
import NudgeUI

/// An answer given on Today, kept on this phone until the server has answered it (specs/020-offline, "Saving"). A
/// promise's words are in it, as an unsent note's are, so never log one. A list this can't read is lost: a new field
/// here, or in what it holds, has to be optional.
struct WaitingChange: Codable, Equatable, Identifiable, Sendable {
    enum What: Codable, Equatable, Sendable {
        /// `day` is an earlier one ("I did it earlier"); nil is the day it was tapped.
        case done(friendIds: [String]?, day: String?)
        case skip
        case callOff(onItsDay: Bool)
        /// Called off once its day had passed.
        case letGo
        /// "We caught up", in place of the nudge to catch up with them if there is one. `details`: what to remember.
        case caughtUp(friendId: String, countsAs: CountsAs, day: String?, details: String? = nil)
        /// Another day for one that was called off or missed: the new promise, as it shows until the server has made it.
        case newDay(PromiseItem)
        /// A nudge promised, as it shows until the server has made it. It keeps the nudge's id.
        case promise(PromiseItem)
        /// A new promise, as it shows until the server has made it, and its Remind me row.
        case make(PromiseItem, NewReminder)
        /// Changed on its card: only what's different is sent.
        case change(from: PromiseItem, to: PromiseItem)
        /// Deleted, before its day.
        case delete
        /// A reminder ticked, or swiped back (false). `bubbleId` is the reminder's, as in the next two.
        case tick(Bool)
        /// New day on "Still need it?": the reminder as it shows until the server has moved it.
        case reminderDay(ReminderItem)
        case deleteReminder
        /// Pings left to the server go out as you'd have got them then: it would work them out from when this arrives.
        case makeReminder(ReminderItem)
        /// From what it was to what it is. A move from its row has an Undo.
        case changeReminder(ReminderItem, to: ReminderItem, hasUndo: Bool)
    }

    /// The tap's id, the same on every try, so the server counts it once. A new promise or a catch-up has it as its own.
    let id: String
    let bubbleId: String
    var what: What
    /// When you tapped: the server counts it for that day.
    let madeAt: Date
    /// What the bubble showed, in the header's total until the server says.
    var stars = 0
    /// A try got no answer after it left the phone, so the server may have it: Undo has to ask.
    var mayHaveArrived = false
    /// Undo was tapped, but the server may have it: it's sent again to learn its change, then undone.
    var undone = false
    /// The change whose Undo took this one with it: if the server says no to that Undo, this comes back.
    var undoneWith: String?
    /// What the pill calls it if the server says no; nil for one that has its words in `what`.
    var name: String?

    /// Short enough for the pill's title.
    var shownName: String? {
        guard let name = name ?? made?.line ?? changed?.line ?? reminder?.what else { return nil }
        return name.count > 40 ? name.prefix(39).trimmingCharacters(in: .whitespaces) + "…" : name
    }

    /// Whether its bubble, or its reminder's row, leaves Today, when that's `today`. A new day's can still have someone
    /// else's part on it.
    func leaves(on today: String) -> Bool {
        switch what {
        case .newDay, .change, .tick: false
        case .promise(let promise), .make(let promise, _): promise.day > today
        case .reminderDay(let reminder), .makeReminder(let reminder), .changeReminder(_, let reminder, _):
            !reminder.inTray(on: today)
        default: true
        }
    }

    /// The promise it makes, until the server has.
    var made: PromiseItem? {
        switch what {
        case .promise(let promise), .make(let promise, _), .newDay(let promise): promise
        default: nil
        }
    }

    /// The id of what isn't on the server until it has this.
    var makes: String? {
        if case .makeReminder(let reminder) = what { reminder.id } else { made?.id }
    }

    /// The promise as changed here, until the server has the change.
    var changed: PromiseItem? {
        if case .change(_, let promise) = what { promise } else { nil }
    }

    /// The reminder as it's made, moved or changed here, until the server has it.
    var reminder: ReminderItem? {
        switch what {
        case .reminderDay(let reminder), .makeReminder(let reminder), .changeReminder(_, let reminder, _): reminder
        default: nil
        }
    }

    /// The tray's rows until the server has this: its own as it leaves it, or a new one that's there on `today`.
    func shown(in rows: [ReminderItem], on today: String) -> [ReminderItem] {
        if let reminder, reminder.inTray(on: today), !rows.contains(where: { $0.id == reminder.id }) {
            // shortcut: last in the tray whatever its time, until the server answers.
            return rows + [reminder]
        }
        return rows.map { $0.id == bubbleId ? shown($0) : $0 }
    }

    /// A reminder's row as it shows until the server has this.
    func shown(_ reminder: ReminderItem) -> ReminderItem {
        switch what {
        case .tick(let done):
            var ticked = reminder
            ticked.done = done
            return ticked
        default: return self.reminder ?? reminder
        }
    }

    /// Done on the day it was tapped, not on an earlier one.
    var doneToday: Bool {
        switch what {
        case .done(_, let day), .caughtUp(_, _, let day, _): day == nil
        default: false
        }
    }

    /// The bubbles it's about: a later change to any of them waits for it.
    var bubbles: Set<String> { [bubbleId, made?.id ?? bubbleId] }

    /// A deleted promise is put back from Recently deleted, and a change has its own Undo on the card.
    var hasUndo: Bool {
        switch what {
        case .newDay, .make, .change, .delete, .tick(false): false
        case .changeReminder(_, _, let hasUndo): hasUndo
        default: true
        }
    }

    /// The bubble the server's Undo takes back: a catch-up made one of its own.
    var undoes: String {
        if case .caughtUp = what { id } else { bubbleId }
    }

    /// A reminder's own Undo; nil for a bubble's.
    var reminderUndo: TodayStore.ReminderUndo? {
        switch what {
        case .tick: .done
        case .reminderDay: .newDay
        case .deleteReminder: .delete
        case .makeReminder: .made
        case .changeReminder: .moved
        default: nil
        }
    }

    /// Undo once the server has it as `changeId`.
    func undo(_ api: Client, _ changeId: String) async -> Saving.Answer<String> {
        switch reminderUndo {
        case nil: await PromiseCalls.undo(api, id: undoes, changeId: changeId).map { _ in changeId }
        case .delete: await ReminderCalls.restore(api, id: bubbleId).map { _ in changeId }
        case .made: await ReminderCalls.forget(api, id: bubbleId).map { _ in changeId }
        default: await ReminderCalls.undo(api, id: bubbleId, actionId: changeId).map { _ in changeId }
        }
    }

    /// Sends it, and answers the change Undo takes back.
    func send(_ api: Client) async -> Saving.Answer<String> {
        switch what {
        case .done(let friendIds, let day):
            await PromiseCalls.keep(
                api, id: bubbleId, actionId: id, friendIds: friendIds, day: day, madeAt: madeAt
            ).map(\.changeId)
        case .skip: await NudgeCalls.skip(api, id: bubbleId, actionId: id, madeAt: madeAt)
        case .callOff(let onItsDay):
            await PromiseCalls.callOff(api, id: bubbleId, actionId: id, onItsDay: onItsDay, madeAt: madeAt)
                .map(\.changeId)
        case .letGo: await PromiseCalls.letGo(api, id: bubbleId, actionId: id, madeAt: madeAt).map(\.changeId)
        case .caughtUp(let friendId, let countsAs, let day, let details):
            await CatchUpCalls.caughtUp(
                api, friendId: friendId, id: id, countsAs: countsAs, day: day, details: details, madeAt: madeAt
            ).map(\.kept.changeId)
        case .newDay(let promise):
            await PromiseCalls.newDay(api, id: bubbleId, newId: id, day: promise.day, madeAt: madeAt).map { _ in id }
        case .promise(let promise):
            // With no change of its own (made before Undo could take it back), the server says no to an Undo.
            await NudgeCalls.promise(api, id: bubbleId, actionId: id, .init(promise), madeAt: madeAt)
                .map { $0.changeId ?? id }
        case .make(let promise, let reminder):
            await PromiseCalls.make(api, id: id, .init(promise), reminder: reminder, madeAt: madeAt).map { _ in id }
        case .change(let before, let after):
            await PromiseCalls.change(
                api, id: bubbleId, actionId: id, from: .init(before), to: .init(after), madeAt: madeAt
            ).map { $0 ?? id }
        case .delete: await PromiseCalls.delete(api, id: bubbleId, madeAt: madeAt).map { _ in id }
        case .tick(true): await ReminderCalls.done(api, id: bubbleId, actionId: id).map { _ in id }
        case .tick(false): await ReminderCalls.notDone(api, id: bubbleId, actionId: id).map { _ in id }
        case .reminderDay(let moved):
            await ReminderCalls.newDay(api, id: bubbleId, actionId: id, day: moved.day, madeAt: madeAt).map { _ in id }
        case .deleteReminder: await ReminderCalls.delete(api, id: bubbleId).map { _ in id }
        case .makeReminder(let reminder):
            await ReminderCalls.make(api, id: bubbleId, actionId: id, .init(reminder), madeAt: madeAt).map { _ in id }
        case .changeReminder(let before, let after, let hasUndo):
            await ReminderCalls.change(
                api, before, to: .init(after), actionId: hasUndo ? id : nil, now: madeAt, madeAt: madeAt
            ).map { _ in id }
        }
    }
}

/// A change the server said no to, until you've closed the pill that says so.
struct RefusedChange: Codable, Identifiable {
    let id: String
    let name: String?
    let why: String?
}

extension Saving.Answer {
    /// A sign-in that ended isn't the server's no: the change waits for the same account.
    var waitingForSignIn: Self {
        if case .refused("unauthorized") = self { .failed(neverLeft: true) } else { self }
    }
}
