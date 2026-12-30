import Foundation
import NudgeUI
import SwiftUI

/// "Also promise to give it to Sam?" or "Make this a promise instead?", asked once on Today, right after a new reminder
/// is saved, with the promise waiting in the sky as a faint bubble (Tim, 2026-12-22). Left alone, the reminder stays as
/// it is.
struct PromiseQuestion: Equatable {
    /// The promise's id, made here, so sending it twice makes one.
    let id: String
    let reminder: ReminderItem
    let friend: FriendItem
    let ask: PromiseAsk
    /// The day you answered with: the card has gone and the bubble fills in while the promise saves.
    var day: String?
    var promised: Bool { day != nil }

    init?(_ reminder: ReminderItem, friend: FriendItem?, id: String = UUID().uuidString.lowercased()) {
        guard let friend, let ask = PromiseAsk(about: reminder, friend: friend) else { return nil }
        self.id = id
        self.reminder = reminder
        self.friend = friend
        self.ask = ask
    }

    /// The promise as Today will show it. The stars are what the server will send: its kind, and 10 more for a promise
    /// made for a later day than today (specs/008-stars-streak, "Kept your word").
    func item(today: String) -> TodayBoard.Item {
        let promisedFor = day ?? (ask.kind == .instead ? reminder.day : nil) ?? today
        let stars = ask.countsAs.stars + (promisedFor > today ? 10 : 0)
        return TodayBoard.Item(
            id: id, kind: .promise, label: "Promise", title: ask.text, line: nil, stars: stars, countsAs: ask.countsAs,
            friends: [.init(id: friend.id, shortName: friend.name, contactId: friend.contactId)], promise: nil)
    }

    func fields(on day: String) -> PromiseCalls.Fields {
        PromiseCalls.Fields(
            text: ask.text, details: ask.details, countsAs: ask.countsAs, day: day, time: nil, place: "",
            friendIds: [friend.id])
    }

    /// Instead of the reminder, the promise keeps the pings you set on it that are still to come; nil with none.
    func pings(after now: Date) -> NewReminder? {
        let toCome = reminder.pings.filter { !$0.sent && (ReminderWords.moment($0).map { $0 > now } ?? false) }
        return toCome.isEmpty ? nil : .pings(toCome)
    }
}

extension TodayStore {
    /// A new reminder is saved: asks its question, when it has one. Only over today's bubbles, where the question and its
    /// own have their place; a reminder made on another day, another tab or a friend's page stays a reminder.
    /// shortcut: not asked with no connection, since a promise in a reminder's place needs one.
    func askToPromise(_ reminder: ReminderItem, friend: FriendItem?) {
        guard tab == .today, shownDay == nil, friendPage == nil, board?.asksForAFriend == false,
            !waiting.all.contains(where: { $0.bubbleId == reminder.id })
        else { return }
        question = PromiseQuestion(reminder, friend: friend)
    }

    /// ×, Keep as reminder, or doing something else. One being saved stays until it has.
    func endQuestion() {
        if question?.promised == false { question = nil }
    }

    /// Your answer. Already promised them that kind, it asks about that first; closed, this question is still there.
    func promiseAskedOrAsk(_ question: PromiseQuestion, on day: String) {
        promiseOrAsk(alreadyPromised(question.ask.countsAs, with: [question.friend.id], on: day)) { [weak self] in
            await self?.promiseAsked(on: day)
        }
    }

    /// Today, Tomorrow, a picked day, or Promise it: the bubble fills in at once. Instead of the reminder, one call
    /// makes the promise and deletes the reminder, so a dropped connection never leaves both or neither.
    func promiseAsked(on day: String) async {
        guard var asked = question, !asked.promised else { return }
        asked.day = day
        question = asked
        let instead = asked.ask.kind == .instead
        let today = board?.days.first?.date ?? NudgeDay.of(.now)
        let started = ContinuousClock.now
        if board?.days.dropFirst().first?.date == day { flying = asked.id }
        await save(
            "Promise it", hiding: instead ? asked.reminder.id : nil,
            bubble: instead ? Self.promise(insteadOf: asked.reminder.id) : asked.id
        ) { [api, asked] in
            await PromiseCalls.make(
                api, id: asked.id, asked.fields(on: day), reminder: instead ? asked.pings(after: .now) : nil,
                fromReminderId: instead ? asked.reminder.id : nil)
        } then: { [weak self] _ in
            var undo = Self.undo(asked.id, asked.id, since: started)
            undo?.reminder = .promised
            self?.show(.note("Promised for \(Self.promisedFor(day, today: today))", detail: nil), undo: undo)
            self?.askToNotify()
        }
        // Today has the real one now; or it isn't for today, or didn't save, and the bubble leaves.
        if question?.id == asked.id { question = nil }
        try? await clock.sleep(for: .seconds(1))
        if flying == asked.id { flying = nil }
    }
}

/// The question itself, in the make chips' place.
struct PromiseQuestionCard: View {
    let question: PromiseQuestion
    let store: TodayStore

    private var today: String { store.board?.days.first?.date ?? NudgeDay.of(.now) }

    var body: some View {
        switch question.ask.kind {
        case .also:
            PromiseAskCard(
                "Also promise to give it to \(plainName(question.friend.name))?",
                choices: [
                    .init("Today", isMain: true) { promise(on: today) },
                    .init("Tomorrow") { promise(on: LocalDay.adding(1, to: today)) },
                    .init("Pick a day") { store.sheet = .askedDay(question) },
                ], onClose: store.endQuestion)
        case .instead:
            PromiseAskCard(
                "Make this a promise instead?",
                choices: [
                    .init("Keep as reminder", action: store.endQuestion),
                    .init("Promise it", isMain: true) { promise(on: question.reminder.day ?? today) },
                ])
        }
    }

    private func promise(on day: String) { store.promiseAskedOrAsk(question, on: day) }
}

/// Pick a day, on "Also promise to give it to Sam?": closed without one, the question is still there.
struct AskedDaySheet: View {
    let question: PromiseQuestion
    let store: TodayStore
    @State private var day: String?

    private var today: String { store.board?.days.first?.date ?? NudgeDay.of(.now) }

    var body: some View {
        NudgeSheet(eyebrow: "New promise", title: question.ask.text) {
            DayChoice(day: $day, today: today)
        } footer: {
            NudgeButton(DayChoice.promiseIt(day)) {
                guard let day else { return }
                store.promiseAskedOrAsk(question, on: day)
            }
            .disabled(day == nil)
            NudgeButton("Cancel", kind: .quiet) { store.sheet = nil }
        }
    }
}

extension View {
    /// Moving on from Today's question answers it: another tab, the box or the reminders tray. The reminder's card can
    /// close over an open tray, which would cover the question, so the tray closes for it.
    func endsPromiseQuestion(_ store: TodayStore, chrome: ChromeState) -> some View {
        onChange(of: chrome.tab != .today || chrome.boxOpen || chrome.trayOpen) { _, movedOn in
            if movedOn { store.endQuestion() }
        }
        .onChange(of: store.question?.id) { _, asked in if asked != nil { chrome.trayOpen = false } }
    }
}
