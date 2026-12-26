import NudgeUI
import SwiftUI

/// "Delete “Take vitamins”?" for a reminder that repeats (specs/016-repeats, rule 8; board "Exploring · repeats and new
/// day", frame 8): this date only, or the repeat. Each button says what stays or what goes.
struct DeleteQuestion: Equatable {
    let title: String
    let message: String
    let justThis: String
    let stays: String
    let goes: String

    /// `rule`: the repeat's coming dates; nil while Coming up hasn't been read, or couldn't be.
    init(_ reminder: ReminderItem, rule: PromiseCalls.RepeatDates?, today: String) {
        title = "Delete “\(reminder.what)”?"
        message = "It repeats \(RepeatQuestion.every(reminder.repeats ?? ""))."
        let day = reminder.day ?? today
        justThis = day == today ? "Just today's" : "Just \(RepeatQuestion.day(day))"
        // A later date's: the others are those before it too.
        stays =
            day == today
            ? Self.later(rule, today: today)
            : rule?.comes(after: day) == false ? "There are none after it" : "The others still come"
        goes =
            reminder.done
            ? "Every one not done yet goes"
            : day == today ? "Today's and every later one go" : "Every one from today on goes"
    }

    /// "Tomorrow's still comes", "Tuesday's still comes" in the week ahead, "The one on Wed, Jan 6 still comes" after it.
    private static func later(_ rule: PromiseCalls.RepeatDates?, today: String) -> String {
        guard let next = rule?.days.filter({ $0 > today }).min() else {
            return rule?.comes(after: today) == false ? "There are none after it" : "Only this one goes"
        }
        if next == LocalDay.adding(1, to: today) { return "Tomorrow's still comes" }
        return next <= LocalDay.adding(7, to: today)
            ? "\(LocalDay.words(next, .dateTime.weekday(.wide)))'s still comes"
            : "The one on \(ReminderWords.happens(next)) still comes"
    }
}

struct DeleteRepeatingSheet: View {
    let reminder: ReminderItem
    let store: TodayStore

    var body: some View {
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        let question = DeleteQuestion(reminder, rule: reminder.regularId.flatMap { store.repeats[$0] }, today: today)
        NudgeSheet(title: question.title, message: question.message) {
            VStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton(question.justThis, detail: question.stays, kind: .choice) {
                    store.sheet = nil
                    Task { await store.delete(reminder) }
                }
                NudgeButton("Stop repeating", detail: question.goes, kind: .choice) {
                    store.sheet = nil
                    Task { await store.stopRepeating(reminder) }
                }
                NudgeButton("Cancel", kind: .quiet) { store.sheet = nil }
            }
        }
        .task { await store.readRepeats() }
    }
}

/// "Stop repeating “Take vitamins”?" over the reminder's card, as a promise's (`StopRepeatingSheet`): Never in its tray.
/// Kept, the card is as you left it.
struct StopRepeatingReminderSheet: View {
    let reminder: ReminderItem
    let today: String
    let stop: () -> Void
    let keep: () -> Void

    var body: some View {
        NudgeSheet(
            title: "Stop repeating “\(reminder.what)”?",
            message: DeleteQuestion(reminder, rule: nil, today: today).goes + "."
        ) {
            VStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton("Stop repeating", kind: .stop, action: stop)
                NudgeButton("Keep it", kind: .choice, action: keep)
            }
        }
    }
}

extension TodayStore {
    /// Before a delete, from anywhere: one that repeats asks first. Answers whether it's asking, so the row stays.
    func asksToDelete(_ reminder: ReminderItem) -> Bool {
        guard reminder.regularId != nil else { return false }
        sheet = .deleteRepeating(reminder)
        return true
    }

    /// Stop repeating: every date not done yet goes, from today's on. In line behind what was sent for this one before.
    func stopRepeating(_ reminder: ReminderItem) async {
        guard let regularId = reminder.regularId else { return }
        let id = reminder.id
        dropStale(of: id)
        dropUndo(for: id)
        dropRetries(of: id)
        let turn = takeTurn(id)
        await save(
            "Stop repeating", hiding: reminder.done ? nil : id, bubble: Self.repeating(id), turn: turn
        ) { [api] in
            await RegularCalls.end(api, id: regularId)
        } then: { [weak self] _ in
            var undo = Self.undo(id, UUID().uuidString, since: turn.began)
            undo?.regularId = regularId
            self?.show(.note("Stopped repeating", detail: reminder.what), undo: undo)
        }
    }
}
