import Foundation
import Testing

@testable import Nudge

/// The check-in's words (specs/008-stars-streak, "The check-in"; boards b3 and b4). Today is Thu, Dec 31.
@MainActor struct CheckInWordsTests {
    private static let today = "2026-12-31"

    private func row(
        _ promised: CheckInPromised? = nil, name: String = "Mom", day: String = "2026-12-30", bubble: String = "b"
    ) -> CheckInRow {
        CheckInRow(
            day: day, bubbleId: bubble, friendId: name, name: name, kind: promised == nil ? .dueDay : .promise,
            promised: promised ?? .did(""), regularId: promised == nil ? nil : "r")
    }

    private func question(_ rows: CheckInRow...) throws -> CheckInQuestion {
        try #require(CheckInQuestion.of(rows).first)
    }

    // The board's own words, and docs/copy.md: a plain name, without its emoji, inside a sentence. Break: a title that
    // isn't a verb asked as "Did you hotpot?", the wrong day named, or "Did you catch up with Leo 🎸 yesterday?".
    @Test func eachKindOfQuestionReadsAsASentence() throws {
        let call = try question(row(.did("call Mom")))
        #expect(call.words(today: Self.today) == "Did you call Mom yesterday?")
        #expect(call.detail(nil) == "You promised to.")
        #expect(CheckInAnswer.allCases.map(call.words) == ["Yes, I did", "Mom cancelled", "Not yet", "Let it go"])

        let hotpot = try question(row(.happened("hotpot with Ingrid"), name: "Ingrid", day: "2026-12-28"))
        #expect(hotpot.words(today: Self.today) == "Did hotpot with Ingrid happen on Monday?")
        #expect(hotpot.words(.yes) == "Yes, it did")

        let due = try question(row(name: "Leo 🎸"))
        #expect(due.words(today: Self.today) == "Did you catch up with Leo yesterday?")
        #expect(due.detail(nil) == "Leo was due.")
        #expect(due.words(.yes) == "Yes")
    }

    // One promise with two friends is one question. Break: it naming only the first, or "Leo cancelled" for both.
    @Test func aPromiseWithTwoFriendsNamesBoth() throws {
        let game = try question(
            row(.did("play a game with Leo"), name: "Leo"), row(.did("play a game with Leo"), name: "Mia"))
        #expect(game.words(today: Self.today) == "Did you play a game with Leo and Mia yesterday?")
        #expect(game.words(.cancelled) == "They cancelled")
        #expect(game.letGoWarning(flame: 0) == "Leo and Mia show Drifting until you catch up.")
    }

    // "Missed dates of one repeating promise share one question." Break: it asking about one of the dates only.
    @Test func severalDatesAreNamedUnderTheQuestion() throws {
        let daily = try question(
            row(.did("call Mom"), day: "2026-12-28", bubble: "1"), row(.did("call Mom"), bubble: "2"))
        #expect(daily.words(today: Self.today) == "Did you call Mom?")
        #expect(daily.detail(nil) == "You promised it for Monday and Wednesday.")
    }

    // "Let it go … puts the flame out, so it says so before you save" (board b4). Break: the warning gone, or a flame
    // named to someone who has none.
    @Test func lettingGoSaysWhatItCosts() throws {
        let call = try question(row(.did("call Mom")))
        #expect(call.letGoWarning(flame: 22) == "This puts out your 22-day flame, and Mom shows Drifting.")
        #expect(call.letGoWarning(flame: 0) == "Mom shows Drifting until you catch up.")
    }

    // Board b3: "Good morning", "Two things from yesterday." Break: days away called yesterday, or the count of rows
    // where one question holds several.
    @Test func theTopSaysHowManyAndFromWhen() async {
        func intro(_ rows: [CheckInRow]) async -> String {
            let store = CheckInStore(source: CheckInTests.Server(rows))
            await store.read()
            return store.intro(today: Self.today)
        }
        #expect(await intro([CheckInTests.mom, CheckInTests.leo]) == "Two things from yesterday.")
        #expect(await intro([CheckInTests.leo]) == "One thing from yesterday.")
        #expect(
            await intro([
                row(.did("call Mom"), day: "2026-12-28", bubble: "1"), row(.did("call Mom"), bubble: "2"),
            ]) == "One thing from the last few days.")
        #expect(CheckInStore.greeting(hour: 9) == "Good morning")
        #expect(CheckInStore.greeting(hour: 21) == "Good evening")
    }
}
