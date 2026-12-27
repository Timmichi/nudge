import Foundation
import Testing

@testable import Nudge

/// The question's words (frame 10; the other forms agreed 2026-12-25), for each way the server words a repeat
/// (rules/repeats.ts, `wordsOf`).
@MainActor struct RepeatQuestionTests {
    private func question(
        _ words: String = "Every Tue", from day: String = "2026-12-22", time: String? = "18:00",
        rule: [String]? = ["2026-12-29", "2027-01-05"], todayHasOne: Bool = true,
        change: (inout PromiseCalls.Fields) -> Void
    ) -> RepeatQuestion {
        let promise = PromiseItem(
            id: "p1", text: "Gym", details: "", countsAs: .meetUp, day: day, time: time, place: nil, keptYourWord: true,
            state: "open", friends: [], sentence: "Gym with Priya")
        let before = PromiseCalls.Fields(promise)
        var after = before
        change(&after)
        return RepeatQuestion(
            promise, .init(words: words, regularId: "r1"), from: before, to: after,
            rule: rule.map {
                .init(time: time, pick: .init(every: .week, weekdays: [2]), startsOn: "2026-12-22", days: $0)
            }, today: "2026-12-22", todayHasOne: todayHasOne)
    }

    // Break: a new time not named, the later dates unnamed when the app knows them, or today's promised on a later card.
    @Test func itSaysWhatEachAnswerDoes() {
        let later = { (fields: inout PromiseCalls.Fields) in fields.time = "19:00" }
        let today = question(change: later)
        #expect(today.title == "Move Gym to 7 PM?")
        #expect(today.message == "Gym with Priya is every Tuesday at 6 PM.")
        #expect(today.justThis == .init(title: "Just Tue Dec 22", detail: "Dec 29 and later stay at 6 PM"))
        #expect(today.everyDate == .init(title: "Every Tuesday from now", detail: "Today's moves to 7 PM too"))
        #expect(question(rule: nil, change: later).justThis.detail == "Later ones stay at 6 PM")

        let next = question(from: "2026-12-29", todayHasOne: false, change: later)
        #expect(next.justThis == .init(title: "Just Tue Dec 29", detail: "The others stay at 6 PM"))
        #expect(next.everyDate.detail == "This one moves to 7 PM too")
    }

    // Break: "Move Gym to 7 PM?" while other things changed too, or "at" with no time.
    @Test func anythingElseIsAChange() {
        let both = question {
            $0.time = "19:00"
            $0.details = "Bring water"
        }
        #expect(both.title == "Change Gym?")
        #expect(both.justThis.detail == "Dec 29 and later stay as they are")
        #expect(both.everyDate.detail == "Today's changes too")
        let untimed = question(time: nil) { $0.time = "19:00" }
        #expect(untimed.message == "Gym with Priya is every Tuesday.")
        #expect(untimed.justThis.detail == "Dec 29 and later stay as they are")
    }

    // Break: "every Every day", or "Every month on the 5th from now", which reads as five days away.
    @Test(arguments: [
        ("Every day", "every day", "Every day from now"),
        ("Weekdays", "every weekday", "Every weekday from now"),
        ("Mon, Wed, Fri", "every Mon, Wed, Fri", "Every Mon, Wed, Fri from now"),
        ("Every 2 weeks on Mon, Wed, Fri", "every 2 weeks on Mon, Wed, Fri", "Every 2 weeks on Mon, Wed, Fri from now"),
        ("Every month on the 5th", "every month on the 5th", "Every month from now"),
    ])
    func howOftenReadsAsASentence(words: String, inside: String, button: String) {
        let asked = question(words) { $0.time = "19:00" }
        #expect(asked.message == "Gym with Priya is \(inside) at 6 PM.")
        #expect(asked.everyDate.title == button)
    }
}
