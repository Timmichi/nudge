import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The check-in's words (specs/008-stars-streak, "The morning check-in"; board "How did yesterday go?", whose own
/// words these are). Today is Thu, Dec 31 with a 22-day flame, unless said.
@MainActor struct CheckInWordsTests {
    private static let mom = row("mom", "Mom", "Call Mom")
    private static let sam = row("sam", "Sam", "Help Sam pack up the old apartment")
    private static let leo = row("leo", "Leo", nil)
    private static let paused = Flame(
        state: .paused, late: ["mom", "sam", "leo"].map { Flame.Late(friendId: $0, daysLate: 1) })

    /// A promise, or a due day without a `title`.
    private static func row(
        _ id: String, _ name: String, _ title: String?, day: String = "2026-12-30", bubble: String? = nil,
        repeats: String? = nil
    ) -> CheckInRow {
        CheckInRow(
            day: day, bubbleId: bubble ?? id, friendId: id, name: name, kind: title == nil ? .dueDay : .promise,
            title: title ?? "Text \(name)", regularId: repeats)
    }

    private static func yes(_ kind: CountsAs? = nil, on day: String? = nil, dates: Set<String> = []) -> CheckInPick {
        CheckInPick(answer: .yes, countsAs: kind, doneOn: day, dates: dates)
    }

    private struct Screen {
        let title: String
        let line: String
        let rows: [String]
        let flame: CheckInWords.FlameLine
        let link: String
    }

    private func screen(
        _ rows: [CheckInRow], _ picks: [String: CheckInPick] = [:], flame: Flame = paused, days: Int = 22,
        today: String = "2026-12-31"
    ) -> Screen {
        let questions = CheckInQuestion.of(rows)
        let words = CheckInWords(questions: questions, picks: picks, today: today)
        return Screen(
            title: words.title, line: words.line,
            rows: questions.map { "\($0.title) · \($0.line(picks[$0.id], today: today))" },
            flame: words.flame(flame, days: days) { id in rows.first { $0.friendId == id }?.name ?? "Priya" },
            link: words.link)
    }

    // Break: a due friend's row showing the idea for them ("Text Leo") as if you had promised it.
    @Test func itOpensWithWhatIsAsked() {
        let opens = screen([Self.mom, Self.sam, Self.leo])
        #expect(opens.title == "How did yesterday go?")
        #expect(opens.line == "Answer all three and Today opens.")
        #expect(
            opens.rows == [
                "Call Mom · You promised", "Help Sam pack up the old apartment · You promised",
                "Catch up with Leo · Due yesterday",
            ])
        #expect(opens.flame.words == "Your 22-day flame keeps going if you did all three.")
        #expect(opens.link == "I didn’t do any of these")
    }

    // Break: the last day to keep the flame named a day early or late.
    @Test func noneDoneSaysHowToKeepTheFlame() {
        let no = CheckInPick(answer: .notYet)
        let none = screen([Self.mom, Self.sam, Self.leo], ["mom": no, "sam": no, "leo": no])
        #expect(none.line == "You can still do them today.")
        #expect(
            none.rows == [
                "Call Mom · Didn’t do it", "Help Sam pack up the old apartment · Didn’t do it",
                "Catch up with Leo · Stays on Today, 1 day late",
            ])
        #expect(none.flame.words == "Your flame waits at 22. Do all three by the end of Friday to keep it.")
        #expect(!none.flame.warns)
        #expect(none.link == "Clear my answers")
    }

    // "Let it go … puts the flame out, and the flame's line says so before you send." Break: the warning missing, or
    // naming the friends you did show up for.
    @Test func lettingGoWarnsWhatItCosts() {
        let picks = ["mom": Self.yes(), "sam": CheckInPick(answer: .letGo), "leo": Self.yes(.text)]
        let some = screen([Self.mom, Self.sam, Self.leo], picks)
        #expect(some.line == "What you did counts for yesterday.")
        #expect(some.rows.last == "Catch up with Leo · Did it")
        #expect(some.flame.words == "Letting this go puts out your 22-day flame, and Sam shows Drifting.")
        #expect(some.flame.warns)
        // With no flame there's nothing to warn about.
        let without = screen([Self.sam], ["sam": CheckInPick(answer: .letGo)], days: 0)
        #expect(without.flame == .init(words: "Sam shows Drifting until you catch up."))
    }

    // Back on Sunday after three days away. Break: days away called yesterday; or Mom, who you did call, named as the
    // friend who put the flame out.
    @Test func daysAwayAskWhichDay() {
        let priya = ["2026-12-31", "2027-01-01", "2027-01-02"].map { day in
            Self.row("priya", "Priya", "Text Priya", day: day, bubble: day, repeats: "texts")
        }
        let picks = [
            "mom": Self.yes(on: "2026-12-30"), "texts": Self.yes(dates: ["2026-12-31", "2027-01-01"]),
            "leo": CheckInPick(answer: .notYet),
        ]
        let flame = Flame(
            state: .out,
            late: [("mom", 4), ("leo", 4), ("priya", 3)].map { Flame.Late(friendId: $0.0, daysLate: $0.1) })
        let away = screen([Self.mom] + priya + [Self.leo], picks, flame: flame, days: 0, today: "2027-01-03")
        #expect(away.title == "What happened since Wednesday?")
        #expect(away.line == "What you did counts for that day.")
        #expect(
            away.rows == [
                "Call Mom · Did it. Which day?", "Text Priya · You promised. Tap the days you did",
                "Catch up with Leo · Was due Wed. Now 4 days late",
            ])
        #expect(away.flame.words == "Your flame went out on Saturday, when Leo was 3 days late.")
    }

    // Thursday's text wasn't sent, so Priya is late from Friday and Saturday is the last day to save the flame.
    // Break: one ticked date of a repeating promise counted as all of them, and the flame said to keep going.
    @Test func aDateLeftUntickedStillHoldsTheFlame() {
        let texts = ["2026-12-30", "2026-12-31"].map { day in
            Self.row("priya", "Priya", "Text Priya", day: day, bubble: day, repeats: "texts")
        }
        let half = screen(
            texts, ["texts": Self.yes(dates: ["2026-12-30"])],
            flame: Flame(state: .paused, late: [Flame.Late(friendId: "priya", daysLate: 2)]), today: "2027-01-01")
        #expect(half.flame.words == "Your flame waits at 22. Do it by the end of Saturday to keep it.")
    }

    // Priya was due on Tuesday, was asked about yesterday, and is two days late: today is her last. Break: a flame said
    // to keep going, or to wait until Friday, while someone the sheet doesn't ask about puts it out tonight.
    @Test func someoneElseLateCountsToo() {
        let flame = Flame(
            state: .paused,
            late: [Flame.Late(friendId: "priya", daysLate: 2), Flame.Late(friendId: "mom", daysLate: 1)])
        #expect(
            screen([Self.mom], ["mom": Self.yes()], flame: flame).flame.words
                == "Your flame waits at 22 until you catch up with Priya.")
        #expect(
            screen([Self.mom], ["mom": CheckInPick(answer: .notYet)], flame: flame).flame.words
                == "Your flame waits at 22. Do it and catch up with Priya by the end of today to keep it.")
    }

    // You promised to call Mom on Tuesday, answered Didn't on Wednesday, and she was due that day too: Thursday's sheet
    // asks only about Wednesday, and today is the last day. Break: "keeps going" on the day the flame goes out.
    @Test func anOlderPromiseStillOpenCounts() {
        let due = Self.row("mom", "Mom", nil)
        let flame = Flame(state: .paused, late: [Flame.Late(friendId: "mom", daysLate: 2)])
        #expect(
            screen([due], ["mom": Self.yes(.text)], flame: flame).flame.words
                == "Your flame waits at 22 until you catch up with Mom.")
    }

    // docs/copy.md: a plain name, without its emoji, inside a sentence. Break: a promise with two friends naming only
    // the first, or "Leo cancelled" for both.
    @Test func aPromiseWithTwoFriendsNamesBoth() throws {
        let game = ["Leo 🎸", "Mia"].map { name in Self.row(name, name, "Play a game with Leo", bubble: "game") }
        let question = try #require(CheckInQuestion.of(game).first)
        #expect(question.title == "Play a game with Leo and Mia")
        #expect(question.cancelled == "They cancelled")
        #expect(CheckInQuestion.of([Self.mom]).first?.cancelled == "Mom cancelled")
        #expect(
            screen(game, ["game": CheckInPick(answer: .letGo)]).flame.words
                == "Letting this go puts out your 22-day flame, and Leo and Mia show Drifting.")
    }

    // The same cost on a promise's own sheet (board b4). Break: a flame named to someone who has none.
    @Test func callingOffLateSaysWhatItCosts() {
        #expect(
            LetGoWords.cost(flame: 22, names: ["Mom"]) == "This puts out your 22-day flame, and Mom shows Drifting.")
        #expect(LetGoWords.cost(flame: 0, names: ["Leo", "Mia"]) == "Leo and Mia show Drifting until you catch up.")
    }
}
