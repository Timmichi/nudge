import Foundation
import NudgeUI

/// What repeats, opened from Coming up (specs/016-repeats, rule 9): its next date's card, or while that date isn't made
/// yet (they're made 7 days ahead) the repeat's own, as the same card.
extension RepeatItem {
    /// The card a promise's row opens. nil for a reminder, for a date up to 7 days ahead that isn't in `made` (the
    /// server has it: it was answered a moment ago, or Today isn't read yet), and for one not made yet while a friend on
    /// it isn't loaded: a card without that friend could take them off.
    /// - Parameters:
    ///   - made: the promises Today and Coming up have.
    ///   - friends: those on it that are loaded.
    func card(made: [PromiseItem], friends: [FriendItem], today: String) -> PromiseItem? {
        guard let countsAs else { return nil }
        if let date = made.first(where: { $0.repeats?.regularId == id && $0.day == next }) { return date }
        guard next > LocalDay.adding(7, to: today), friends.count == friendIds.count else { return nil }
        return PromiseItem(
            id: id, text: text, details: details, countsAs: countsAs, day: next, time: time, place: place,
            keptYourWord: false, state: "open",
            friends: friends.map { .init(id: $0.id, shortName: $0.name, contactId: $0.contactId, state: "open") },
            reminder: reminder, shortSentence: shortSentence, repeats: .init(words: words, regularId: id),
            partOfDay: partOfDay)
    }

    /// The same for a reminder's row; `made` is the reminders Today and Coming up have. It opens before its friend is
    /// loaded, as any reminder does: only × on their face, or their name leaving its words, takes them off.
    func reminderCard(made: [ReminderItem], today: String) -> ReminderItem? {
        guard !isPromise else { return nil }
        if let date = made.first(where: { $0.regularId == id && $0.day == next && !$0.done }) { return date }
        guard next > LocalDay.adding(7, to: today) else { return nil }
        return ReminderItem(
            id: id, friendId: friendIds.first, what: text, details: details, happensOn: next, day: next, pings: pings,
            repeats: words, regularId: id)
    }
}

extension PromiseItem {
    /// A date of a repeat that isn't made yet: it goes by the repeat's own id.
    var isNotMade: Bool { repeats?.regularId == id }
}

extension ReminderItem {
    /// The same for a reminder.
    var isNotMade: Bool { regularId == id }
}

extension TodayStore {
    /// The open promises of the days Today has.
    var promises: [PromiseItem] { board?.days.flatMap(\.open).compactMap(\.promise) ?? [] }

    /// "Skip this one" on a date not made yet: it's called off, at no cost, with Undo. It doesn't ask "Still want to?",
    /// as the next date comes by itself.
    func skipNotMade(_ promise: PromiseItem) async {
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        await save("Skip a date", hiding: nil, bubble: "\(promise.id)/skip") { [api] in
            await RegularCalls.skip(api, id: promise.id, actionId: actionId, day: promise.day)
        } then: { [weak self] skipped in
            self?.show(
                .note("Called off", detail: promise.line),
                undo: Self.undo(skipped.bubbleId, skipped.changeId, since: started))
            if skipped.askToEnd { self?.askToStop(promise) }
        }
    }
}
