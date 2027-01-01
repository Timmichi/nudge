import Foundation
import NudgeUI

/// Reminders on Today (specs/012-reminders): opening the reminder card, and the tray's answers. Each acts at once: the
/// row leaves the tray before the server answers, and comes back with "Couldn't save · Try again" if it can't be saved.
extension TodayStore {
    /// ＋ Reminder, or a friend's menu: the reminder card on the day ＋ Promise would start on (spec, "Smaller rules": a
    /// blank card starts on the day Today's strip shows, or today).
    func newReminder(onToday: Bool, friendId: String? = nil) {
        sheet = .reminder(friendId: friendId, day: startDay(onToday: onToday))
    }

    /// Remind me instead, on a just-in-time or birthday nudge (spec 8): the reminder card filled in with its friend, its
    /// words and details, and its day (9 AM, or an hour from now once that has passed). Saving it Skips the nudge, so it
    /// leaves Today.
    func remindInstead(of nudgeId: String, friendId: String?, what: String, details: String, day: String?) {
        sheet = .reminder(friendId: friendId, day: day, what: what, details: details, fromBubbleId: nudgeId)
    }

    /// Remind me, after a call-off or a rhythm renewal (spec, "Smaller rules"): a reminder for today at the default time
    /// (9 AM, or an hour from now once that has passed; the server works it out), saved at once. The pill says when it
    /// pings, "Reminder at 4:15 PM", and its Undo deletes the reminder for good. `askPush` is the first-reminder
    /// notification ask (`PushNotifications.askAfterSave`), as on the reminder card: it runs once this has saved with a
    /// ping to send. `save` has already read Today again, so the tray has the row.
    func remindMe(friendId: String?, what: String, now: Date = .now, askPush: () async -> Void = {}) async {
        let fields = ReminderDraft(what: what, friendId: friendId)
        let (change, made) = Self.making(fields, actionId: UUID().uuidString, now: now)
        func pill(_ reminder: ReminderItem) -> Pill.Kind {
            let title = reminder.pings.first.map { "Reminder at \(PromiseItem.clock($0.time))" } ?? "Reminder set"
            return .note(title, detail: reminder.what)
        }
        var pings = false
        await save("Remind me", hiding: nil, waiting: (change, pill(made))) { [api] in
            await ReminderCalls.make(api, id: made.id, actionId: change.id, fields, madeAt: change.madeAt)
        } then: { [weak self] reminder in
            pings = !reminder.pings.isEmpty
            self?.show(pill(reminder), undo: Undo(bubbleId: reminder.id, changeId: change.id, reminder: .made))
        }
        if pings || waiting[change.id] != nil { await askPush() }
    }

    /// Makes a reminder from its card. With no answer it's kept on this phone, and that counts as saved.
    func makeReminder(_ fields: ReminderDraft, actionId: String) async -> Saving.Answer<ReminderItem> {
        let (change, made) = Self.making(fields, actionId: actionId)
        // shortcut: one that answers a nudge needs a connection, since the nudge can have been answered elsewhere.
        let waits = fields.fromBubbleId == nil
        if waits { _ = await startWaiting(change) }
        let answer = await Saving.send("Make reminder", pause: retryPause, clock: clock) { [api] in
            await ReminderCalls.make(api, id: made.id, actionId: actionId, fields, madeAt: change.madeAt)
        }
        return waits && stillWaits(change, after: answer.waitingForSignIn) ? .saved(made) : answer
    }

    private static func making(
        _ fields: ReminderDraft, actionId: String, now: Date = .now
    ) -> (WaitingChange, ReminderItem) {
        let made = ReminderItem(making: fields, id: actionId.lowercased(), now: now)
        return (WaitingChange(id: actionId, bubbleId: made.id, what: .makeReminder(made), madeAt: now), made)
    }

    /// A change to keep on this phone until it's answered; nil for one that repeats.
    /// shortcut: that needs a connection, since its other dates are the server's.
    private func changing(_ reminder: ReminderItem, to fields: ReminderDraft, hasUndo: Bool = false) -> WaitingChange? {
        guard reminder.regularId == nil, fields.repeats == nil else { return nil }
        return WaitingChange(
            id: UUID().uuidString, bubbleId: reminder.id,
            what: .changeReminder(reminder, to: reminder.changed(to: fields), hasUndo: hasUndo), madeAt: .now)
    }

    /// Make it a reminder instead, on a promise before its day (spec 8): it leaves Today at once, called off at no cost,
    /// and its reminder joins the tray on its day. No Undo: the reminder can be made a promise again from its menu.
    func makeReminderInstead(_ promise: PromiseItem) async {
        let actionId = UUID().uuidString
        await save("Make it a reminder", hiding: promise.id) { [api] in
            await ReminderCalls.instead(api, promiseId: promise.id, actionId: actionId)
        } then: { [weak self] reminder in
            self?.show(.note("Now a reminder", detail: reminder.what))
        }
    }

    /// "Make it a promise" in a reminder's menu: the promise card with its words, its friend and its day, once an Undo on
    /// its way has its answer (`onceSaved`); saving the promise deletes the reminder (specs/012-reminders, "Smaller
    /// rules").
    func makePromise(
        from reminder: ReminderItem, friend: FriendItem?, busy: @autoclosure @escaping () -> Bool = false
    ) {
        // Their friend not loaded yet: never a promise to yourself in their place.
        if reminder.friendId != nil, friend == nil {
            return show(
                .note(
                    "Couldn't open the promise", detail: "Your friends are still loading. Try again.", sentence: true))
        }
        let with = friend.map {
            [PromiseItem.Friend(id: $0.id, shortName: $0.name, contactId: $0.contactId, state: "open")]
        }
        onceSaved(reminder, busy: busy()) { [weak self] reminder in
            // A promise's title is shorter than a reminder's: cut to fit, as the chat's cards are.
            self?.sheet = .card(
                .new(with ?? [], text: WhatField.fitted(reminder.what), day: reminder.day, from: reminder))
        }
    }

    /// The promise made from it is saved: the reminder is deleted, quietly, so the plan shows once, as the promise (Tim,
    /// 2026-12-22: done, it sat under Done with a green tick as if the plan had already happened). It waits in
    /// Settings → Recently deleted for 30 days like any deleted reminder.
    func reminderBecamePromise(_ reminder: ReminderItem) async {
        dropStale(of: reminder.id)
        dropUndo(for: reminder.id)
        dropRetries(of: reminder.id)
        await save("Reminder made a promise", hiding: reminder.id, turn: takeTurn(reminder.id)) { [api] in
            await ReminderCalls.delete(api, id: reminder.id)
        } then: { _ in
        }
    }

    /// The pencil on a tray row, or a reminder tapped in Coming up: its card, to change it. With other words than
    /// its own (`what`), or on the day picker for its time.
    func editReminder(_ reminder: ReminderItem, what: String? = nil, page: ReminderPage? = nil) {
        sheet = .editReminder(reminder, what: what, page: page)
    }

    /// A reminder tapped in Coming up: its card, once an Undo on its way has its answer. It opens as Today has it when
    /// it's there, since Coming up is read after Today.
    func editFromComingUp(_ reminder: ReminderItem) {
        let tapped = tab
        let now = board?.reminders.first { $0.id == reminder.id && !$0.done } ?? reminder
        onceSaved(now, busy: self.tab != tapped) { [weak self] in self?.editReminder($0) }
    }

    /// Opens something on a reminder as it's saved (from /code-review). While `saving` or an Undo is on its way, that's
    /// once Today shows it, or can't be read: an Undo can move it, and a ping picked before that would be left on the day
    /// it moved from. Not at all when one couldn't be saved (the pill says so, with Try again), when the reminder has
    /// left the tray, or when something else was opened meanwhile (`busy`).
    func onceSaved(
        _ reminder: ReminderItem, after saving: Task<Bool, Never>? = nil, busy: @autoclosure @escaping () -> Bool,
        open: @escaping (ReminderItem) -> Void
    ) {
        let undo = undosOnTheirWay[reminder.id]
        guard saving != nil || undo != nil else { return open(reminder) }
        Task {
            // Undo can also be tapped while `saving` is still on its way.
            guard await saving?.value ?? true, await (undosOnTheirWay[reminder.id] ?? undo)?.value ?? true,
                sheet == nil, !busy(),
                let now = board?.reminders.first(where: { $0.id == reminder.id && !$0.done })
            else { return }
            open(now)
        }
    }

    /// The words changed right in the tray (Tim, 2026-12-21): only they are sent, without the spaces around them. Left
    /// empty or unchanged, nothing is sent. `was`: the words last sent, which can be newer than the board's while an
    /// earlier change is still on its way. Answers whether it's saved (so does `changeInRow`): the pencil waits for it.
    @discardableResult
    func changeWords(_ reminder: ReminderItem, from was: String, to words: String) async -> Bool {
        let what = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty, what != was else { return true }
        var before = reminder
        before.what = was
        var fields = ReminderDraft(reminder)
        fields.what = what
        dropBeforeChange(of: reminder.id)
        let change = changing(before, to: fields)
        let done = await save(
            "Change reminder words", hiding: nil, turn: takeTurn(reminder.id), waiting: change.map { ($0, nil) }
        ) { [api, before, fields] in
            await ReminderCalls.change(api, before, to: fields, madeAt: change?.madeAt)
        } then: { [weak self] in
            self?.savedReminder($0)
        }
        return done || isWaiting(change)
    }

    private func isWaiting(_ change: WaitingChange?) -> Bool { change.flatMap { waiting[$0.id] } != nil }

    /// The due day and pings, who it's for or the details changed right in the row (Tim, 2026-12-22: no full card from
    /// the tray): only what changed is sent, and Today reads again so the row shows it. Nothing changed, nothing is
    /// sent.
    /// `pill`: what the pill says once it's saved ("Moved to Thu, Nov 26"), over `detail` or the reminder's words, with
    /// Undo (Tim, 2026-12-23); one that isn't saved shows why instead.
    /// `askPush` runs once it has saved with a ping, as on the card: a first ping can be added from the row. `turn`: its
    /// place in line, when it already has one.
    @discardableResult
    func changeInRow(
        _ reminder: ReminderItem, pill: (title: String, detail: String?)? = nil, in turn: ReminderTurn? = nil,
        askPush: () async -> Void = {}, _ change: (inout ReminderDraft) -> Void
    ) async -> Bool {
        let before = ReminderDraft(reminder)
        var changed = before
        change(&changed)
        guard changed != before else {
            turn?.end()
            return true
        }
        dropBeforeChange(of: reminder.id)
        let fields = changed
        // Only a new day has an Undo on one that repeats.
        let everyDate =
            reminder.regularId != nil && RegularCalls.ReminderChange(reminder, to: fields)?.isEveryDates == true
        let waits = changing(reminder, to: fields, hasUndo: pill != nil)
        let actionId = pill == nil || everyDate ? nil : waits?.id ?? UUID().uuidString
        let movedPill = pill.map {
            Pill.Kind.note($0.title, detail: $0.detail ?? reminder.what, sentence: $0.detail != nil)
        }
        var pings = false
        let turn = turn ?? takeTurn(reminder.id)
        let done = await save(
            "Change reminder", hiding: nil, turn: turn, waiting: waits.map { ($0, movedPill) }
        ) { [api] in
            await ReminderCalls.change(api, reminder, to: fields, actionId: actionId, madeAt: waits?.madeAt)
        } then: { [weak self] reminder in
            pings = !reminder.pings.isEmpty
            self?.savedReminder(reminder)
            // A tick or a delete made since has the pill.
            guard let self, let movedPill, !self.overtaken(reminder.id) else { return }
            guard let actionId else { return self.show(.note("Reminder changed", detail: reminder.what)) }
            self.show(movedPill, undo: self.undo(.moved, reminder.id, actionId, since: turn.began, in: turn))
        }
        let kept = isWaiting(waits)
        if kept { pings = waits?.reminder?.pings.isEmpty == false }
        if pings { await askPush() }
        return done || kept
    }

    /// ✓ on "Day and pings". It can open on a change still being saved, so once its turn comes it's compared with the
    /// reminder as the server has it: if that change wasn't saved, this one sends it too, and the pill says so (from
    /// /code-review).
    func changeDue(_ due: DuePicking, askPush: () async -> Void) async -> Bool {
        let turn = takeTurn(due.reminder.id)
        await turn.comes()
        var due = due
        if let now = board?.reminders.first(where: { $0.id == due.reminder.id }) { due.reminder = now.forEditing }
        return await changeInRow(due.reminder, pill: due.pill, in: turn, askPush: askPush, due.save)
    }

    /// Before a change to it is sent: what the change would undo, or make the server refuse, goes. Remind me's Undo
    /// stays, since it deletes the reminder, changed or not.
    private func dropBeforeChange(of id: String) {
        dropRetries(of: Self.promise(insteadOf: id))
        dropMovesUndo(of: id)
    }

    /// A move's Undo, on the pill or waiting for Try again: the change ends it on the server.
    private func dropMovesUndo(of id: String) {
        dropRetries(of: Self.undoing(id))
        if pill?.undo?.reminder != .made { dropUndo(for: id) }
    }

    /// Made, or changed (`changed`, with its words): the pill says so, and Today and Coming up read again so the tray
    /// has it.
    func reminderSaved(_ reminder: ReminderItem, changed: Bool = false) async {
        if changed { dropStale(of: reminder.id) }
        show(changed ? .note("Reminder changed", detail: reminder.what) : .note("Reminder saved", detail: nil))
        await load()
        if let afterSave { Task { await afterSave() } }
    }

    /// Before a tick: one with a ping still to come asks "It still pings you Fri at 9 AM" first (spec 4). Answers
    /// whether it's asking, so the row isn't ticked yet.
    func asksFirst(_ reminder: ReminderItem, now: Date = .now) -> Bool {
        guard let ping = reminder.pingToCome(now: now) else { return false }
        sheet = .keepReminder(reminder, ping)
        return true
    }

    /// Mark it done: under Done in the tray at once, and no more pings.
    func markDone(_ reminder: ReminderItem) async {
        dropStale(of: reminder.id)
        await answer(reminder, done: true)
    }

    /// A done one swiped right (spec 012, point 4): back with the others at once, its pings still to come ringing again.
    /// No pill, as in the motion prototype: swiping it right again ticks it again.
    func notDone(_ reminder: ReminderItem) async { await answer(reminder, done: false) }

    /// The latest swipe wins (spec 012, point 4): it shows at once, and is sent once what came before it has its answer,
    /// so the server never gets them in the wrong order. `undoing`: the tick Undo takes back.
    func answer(_ reminder: ReminderItem, done: Bool, undoing: String? = nil) async {
        // An older Undo or Try again would no longer fit.
        dropUndo(for: reminder.id)
        dropRetries(of: reminder.id)
        dropRetries(of: Self.undoing(reminder.id))
        // Nothing but swipes since the one on its way: this one goes in its place in line, if it still has to.
        if let last = answering[reminder.id], last.turn === line[reminder.id] {
            answering[reminder.id]?.done = done
            redraw()
            return await last.sending.value
        }
        let turn = takeTurn(reminder.id)
        let sending = Task { await send(reminder, done, in: turn, undoing: undoing) }
        answering[reminder.id] = ReminderAnswer(done: done, turn: turn, sending: sending)
        redraw()
        await sending.value
    }

    private func send(_ reminder: ReminderItem, _ asked: Bool, in turn: ReminderTurn, undoing: String? = nil) async {
        let id = reminder.id
        let (tab, covered) = (tab, covered)
        await turn.comes()
        // Swiped again while it waited: only the last swipe is sent.
        let done = answering[id].flatMap { $0.turn === turn ? $0.done : nil } ?? asked
        let undoing = done == asked ? undoing : nil
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        let ticked = Pill.Kind.note("Done", detail: reminder.what)
        let change = WaitingChange(id: actionId, bubbleId: id, what: .tick(done), madeAt: .now, name: reminder.what)
        var last = false
        await save(
            done ? "Reminder done" : "Reminder not done", hiding: nil, bubble: id, turn: turn,
            answered: { last = self.settled(reminder, done, in: turn) },
            again: { [weak self] in await self?.answer(reminder, done: done) },
            wanted: { last && !saving.contains(id) }, waiting: (change, done ? ticked : nil),
            { [api] in
                if let undoing { return await ReminderCalls.undo(api, id: id, actionId: undoing) }
                return done
                    ? await ReminderCalls.done(api, id: id, actionId: actionId)
                    : await ReminderCalls.notDone(api, id: id, actionId: actionId)
            },
            then: { [weak self] saved in
                guard let self else { return }
                self.savedDone(id, done)
                guard last, done, !self.saving.contains(id) else { return }
                self.askToCount(reminder, from: tab, covered: covered)
                let undo = self.undo(.done, id, actionId, since: started, in: turn)
                guard saved.repeats != nil else { return self.show(ticked, undo: undo) }
                let next = ReminderWords.nextOne(saved, today: self.reminderToday)
                self.show(.note("Done", detail: next, sentence: true), undo: undo)
            }
        )
        // It waits on this phone, and what you did is asked as if it had saved.
        if waiting[actionId] != nil, last, done, !saving.contains(id) {
            askToCount(reminder, from: tab, covered: covered)
        }
    }

    /// "Did you catch up?", after a tick about a friend. Not over whatever was opened since the tick: not answering is a
    /// No. The tray it was ticked in is fine.
    private func askToCount(_ reminder: ReminderItem, from startedOn: TabBar.Tab, covered wasCovered: Bool) {
        guard reminder.friendId != nil, sheet == nil, tab == startedOn, friendPage == nil, wasCovered || !covered
        else { return }
        sheet = .count(CountAsk(reminder: reminder))
    }

    /// The day today's reminders are for: the server's, or this phone's before Today is read.
    private var reminderToday: String { board?.days.first?.date ?? NudgeDay.of(.now) }

    /// `done` was sent, and its answer is in or never came. Settled when it's still what the last swipe asked for: from
    /// then on the row shows what the server has. If not, that's sent next, in the same turn or in the later swipe's own.
    private func settled(_ reminder: ReminderItem, _ done: Bool, in turn: ReminderTurn) -> Bool {
        let last = answering[reminder.id]
        if let last, last.turn === turn, last.done != done {
            answering[reminder.id]?.sending = Task { await send(reminder, last.done, in: turn) }
            return false
        }
        turn.end()
        guard last?.turn === turn else { return false }
        answering[reminder.id] = nil
        return true
    }

    /// A place in line for what's about to be sent for a reminder. Each waits for the server's answer to the one before,
    /// so the server gets them in the order they were made: a tick that got there before an earlier change would lose its
    /// Undo to it.
    func takeTurn(_ id: String) -> ReminderTurn {
        let turn = ReminderTurn(id)
        join(turn)
        return turn
    }

    /// Goes to the end of the line: a new turn, or one sent again with Try again.
    func join(_ turn: ReminderTurn) {
        turn.wait(for: line[turn.id])
        line[turn.id] = turn
    }

    /// Ticked or taken off the tray since: what came before says nothing more. Swiped back, it still does, since that
    /// has no pill of its own.
    func overtaken(_ id: String) -> Bool { answering[id]?.done == true || saving.contains(id) }

    /// The card's change, in line with the rest. The card says how it went, and drops Promise it once it's saved.
    /// - Parameters:
    ///   - repeatId: for one that starts to repeat, the same for each try from one card, so it's never made twice.
    ///   - again: an earlier try from the card may have made that repeat.
    func sendChange(
        _ reminder: ReminderItem, to fields: ReminderDraft, repeatId: String = UUID().uuidString,
        again: Bool = false
    ) async -> Saving.Answer<ReminderItem> {
        dropMovesUndo(of: reminder.id)
        let turn = takeTurn(reminder.id)
        await turn.comes()
        defer { turn.end() }
        let change = changing(reminder, to: fields)
        // What still waits on this phone about it goes first.
        let isBehind = if let change { await startWaiting(change) } else { await isBehindAnother(reminder.id) }
        var answer = Saving.Answer<ReminderItem>.failed(neverLeft: true)
        if !isBehind {
            answer = await Saving.send("Change reminder", pause: retryPause, clock: clock) { [api] in
                if reminder.regularId == nil, let repeats = fields.repeats {
                    return await RegularCalls.makeReminder(
                        api, actionId: repeatId, fields, repeats: repeats, again: again, from: reminder)
                }
                return await ReminderCalls.change(api, reminder, to: fields, madeAt: change?.madeAt)
            }
        }
        // Kept on this phone, that counts as saved.
        if let change, stillWaits(change, after: answer.waitingForSignIn) {
            return .saved(reminder.changed(to: fields))
        }
        guard change != nil || !isBehind else { return answer }
        if case .saved(let reminder) = answer {
            savedReminder(reminder)
            // Read again when its card needs it.
            if let id = reminder.regularId, fields.repeats != nil { repeats[id] = nil }
        } else if reminder.regularId != nil || fields.repeats != nil {
            // Its new day, or the repeat it starts, goes first and can have saved when the rest didn't.
            await load()
        }
        return answer
    }

    /// Undo for what was sent in `turn` at `started`: none once something newer waits, which would end it on the server.
    private func undo(
        _ what: ReminderUndo, _ id: String, _ actionId: String, since started: ContinuousClock.Instant,
        in turn: ReminderTurn
    ) -> Undo? {
        guard line[id] === turn else { return nil }
        var undo = Self.undo(id, actionId, since: started)
        undo?.reminder = what
        return undo
    }

    /// New day on "Still need it?" (spec 5): its pings move to that day; No day yet keeps it in the tray.
    func newDay(_ reminder: ReminderItem, _ choice: ReminderNewDay) async {
        let today = reminderToday
        let day = choice.day(from: today)
        dropStale(of: reminder.id)
        dropUndo(for: reminder.id)
        dropRetries(of: reminder.id)
        let turn = takeTurn(reminder.id)
        var moved = reminder
        moved.day = day
        moved.daysLate = nil
        if reminder.regularId == nil { moved.happensOn = day }
        moved.pings =
            if let day, let from = reminder.day { ReminderCardPings.moved(reminder.pings, from: from, to: day) } else {
                []
            }
        let change = WaitingChange(
            id: UUID().uuidString, bubbleId: reminder.id, what: .reminderDay(moved), madeAt: .now)
        let title = day.map { "Moved to \(MoveCost.words($0, today: today))" } ?? "Moved to No day yet"
        let movedPill = Pill.Kind.note(title, detail: reminder.what)
        await save("Reminder new day", hiding: reminder.id, turn: turn, waiting: (change, movedPill)) { [api] in
            await change.send(api)
        } then: { [weak self] _ in
            guard let self else { return }
            self.show(movedPill, undo: self.undo(.newDay, reminder.id, change.id, since: turn.began, in: turn))
        }
    }

    /// Delete, from a swipe or "Still need it?": 30 days in Recently deleted; Undo brings it back. Answers whether
    /// it's gone: deleted, or waiting on this phone to be.
    @discardableResult
    func delete(_ reminder: ReminderItem) async -> Bool {
        dropStale(of: reminder.id)
        dropUndo(for: reminder.id)
        dropRetries(of: reminder.id)
        dropRetries(of: Self.repeating(reminder.id))
        // Its own id: deleting it again after an Undo gets a new pill with its full 6 s.
        let change = WaitingChange(
            id: UUID().uuidString, bubbleId: reminder.id, what: .deleteReminder, madeAt: .now, name: reminder.what)
        let deleted = Pill.Kind.note("Deleted", detail: Pill.deletedTo, sentence: true)
        let answered = await save(
            "Delete reminder", hiding: reminder.id, turn: takeTurn(reminder.id), waiting: (change, deleted)
        ) { [api] in
            await change.send(api)
        } then: { [weak self] _ in
            self?.show(deleted, undo: Undo(bubbleId: reminder.id, changeId: change.id, reminder: .delete))
        }
        return answered || waiting[change.id] != nil
    }
}

/// A reminder's tick, or its un-tick, that the server doesn't have yet.
struct ReminderAnswer {
    /// What the last swipe asked for: Today shows it.
    var done: Bool
    let turn: ReminderTurn
    /// The answer on its way, which can be an older one.
    var sending: Task<Void, Never>
}

/// One place in a reminder's line (`TodayStore.takeTurn`): its turn comes once the one before it is over.
@MainActor final class ReminderTurn {
    let id: String
    /// When its turn first came, which can be a while after it was made on a slow connection: the server's 10 s for an
    /// Undo count from then, also when it's sent again.
    private(set) var began = ContinuousClock.now
    private(set) var came = false
    private var before: Task<Void, Never>?
    private var over: Task<Void, Never>?
    private var ending: AsyncStream<Void>.Continuation?

    init(_ id: String) { self.id = id }

    func wait(for last: ReminderTurn?) {
        before = last?.over
        let (open, ending) = AsyncStream<Void>.makeStream()
        self.ending = ending
        over = Task { for await _ in open {} }
    }

    /// Waits for its turn. A swipe's second request goes in the same one, at once.
    func comes() async {
        await before?.value
        before = nil
        if !came { began = .now }
        came = true
    }

    /// Answered, or never will be: the next one's turn.
    func end() { ending?.finish() }
}
