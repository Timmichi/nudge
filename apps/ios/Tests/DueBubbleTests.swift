import NudgeUI
import Testing

@testable import Nudge

/// How a friend who's due shows on Today (specs/008-stars-streak, "Due days on Today" and "Stars"; board a1 to a5).
@MainActor struct DueBubbleTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private static let today = "2026-12-30"

    /// Wednesday, Dec 30 with one bubble for Leo, as the server sends it.
    private func item(
        kind: String = "nudge", type: String? = "rhythm", text: String = "Ask about the new job",
        label: String = "Rhythm · due today", writtenBy: String = "nudge", daysLate: Int? = nil,
        dueOn: String? = nil, time: String? = nil, day: String = today, bonus: Int = 0, onOffer: Bool = false
    ) async throws -> TodayBoard.Item {
        let quoted = { (words: String?) in words.map { #""\#($0)""# } ?? "null" }
        let late = daysLate.map { #","daysLate":\#($0)"# } ?? ""
        let due = dueOn.map { #","rhythmDueOn":"\#($0)""# } ?? ""
        let bubble =
            #"{"id":"b1","kind":"\#(kind)","nudgeType":\#(quoted(type)),"text":"\#(text)","details":"","#
            + #""countsAs":"text","stars":10,"day":"\#(day)","time":\#(quoted(time)),"state":"open","#
            + #""label":"\#(label)","line":"This, or any catch-up today","place":null,"firstDay":null,"#
            + #""keptYourWord":\#(onOffer),"bonusStars":\#(bonus),"makesUpForBubbleId":null,"writtenBy":"\#(writtenBy)","#
            + #""friends":[{"id":"leo","shortName":"Leo 🎸","state":"open","doneOn":null\#(due)}]\#(late)}"#
        let store = TodayStore(
            api: APIClient.make(
                config: config,
                transport: FakeServer([
                    .json(
                        .ok,
                        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"\#(Self.today)","name":"Wed","#
                            + #""bubbles":[\#(bubble)],"friends":[],"done":0,"total":1}]}"#)
                ]), accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        await store.load()
        return try #require(store.board?.days.first?.open.first)
    }

    // Spec, "Stars": a text is 10, and 20 as a kept promise; a promise made for the day you made it earns no Kept your
    // word. Break: the bubble saying 10 for a promise that pays 20, or adding the bonus to one that can't earn it.
    @Test func aPromisesBubbleCountsKeptYourWord() async throws {
        #expect(try await item(kind: "promise", type: nil, bonus: 10, onOffer: true).starsShown == 20)
        #expect(try await item(kind: "promise", type: nil, bonus: 10, onOffer: false).starsShown == 10)
        #expect(try await item().starsShown == 10)
    }

    // Spec: "Its label is Due today, then 1 day late"; 6 PM on the due day it's still today. Break: "late" from the
    // due day itself, "1 days late", or the evening's "due tonight" falling back to the old small line.
    @Test func theLabelSaysDueTodayThenHowLate() async throws {
        #expect(try await item().dueLabel(on: Self.today) == "Due today")
        #expect(try await item(label: "Rhythm · due tonight").dueLabel(on: Self.today) == "Due today")
        #expect(try await item(label: "Rhythm · 1 day late", daysLate: 1).dueLabel(on: Self.today) == "1 day late")
        #expect(try await item(label: "Rhythm · 3 days late", daysLate: 3).dueLabel(on: Self.today) == "3 days late")
        // A nudge for later this week isn't due, and keeps its own small line.
        #expect(try await item(label: "Rhythm · due Fri").dueLabel(on: Self.today) == nil)
    }

    // Board b1: "Due today. Anything you do counts." under the sheet's title. Break: how late lost, or a missing label
    // leaving a stray full stop.
    @Test func theSheetSaysAnythingCounts() async throws {
        #expect(try await item().dueDetail(on: Self.today) == "Due today. Anything you do counts.")
        #expect(
            try await item(label: "Rhythm · 2 days late", daysLate: 2).dueDetail(on: Self.today)
                == "2 days late. Anything you do counts.")
        #expect(try await item(label: "Rhythm · due Fri").dueDetail(on: Self.today) == "Anything you do counts.")
    }

    // From midnight until the day ends at 3 AM, today's card and a friend who's due say tonight, on the bubble and its
    // sheet (specs/004-today). Break: "Due today" at 1 AM, when the date has changed, or "1 day late" becoming tonight.
    @Test func afterMidnightItsTonight() async throws {
        let due = try await item()
        #expect(due.bubbleLabel(on: Self.today, pastMidnight: true) == "Due tonight")
        #expect(due.dueDetail(on: Self.today, pastMidnight: true) == "Due tonight. Anything you do counts.")
        #expect(
            due.promiseIsLate(on: Self.today, pastMidnight: true)
                == "Leo is due tonight and would be late until then.")
        let late = try await item(label: "Rhythm · 1 day late", daysLate: 1)
        #expect(late.bubbleLabel(on: Self.today, pastMidnight: true) == "1 day late")
    }

    // "Any other promise never moves the due day", so promising a later day says what it costs. Break: a tap on
    // tomorrow that looks as if it saves the flame.
    @Test func promisingALaterDaySaysLeoWouldBeLate() async throws {
        #expect(try await item().promiseIsLate(on: Self.today) == "Leo is due today and would be late until then.")
        #expect(
            try await item(label: "Rhythm · 2 days late", daysLate: 2).promiseIsLate(on: Self.today)
                == "Leo stays late until then.")
    }

    // Leo's bubble after you let go of a promise with him: he shows Drifting until you do something, but he isn't due,
    // so a promise for tomorrow makes nobody late. Break: "Leo is due today" said on a day he isn't.
    @Test func afterLettingGoNothingSaysLeoIsDue() async throws {
        let letGo = try await item(label: "Rhythm")
        #expect(letGo.sheetTitle == "Catch up with Leo")
        #expect(letGo.bubbleLabel(on: Self.today) == nil)
        #expect(letGo.bubbleEyebrow(on: Self.today) == "")
        #expect(letGo.dueDetail(on: Self.today) == "Anything you do counts.")
        #expect(letGo.promiseIsLate(on: Self.today) == nil)
    }

    // Spec 004, "The words on a bubble": a promise for today says so, with its time; missed, it says how late. Break:
    // "Due today" on a promise, today left out, or a later day's promise said to be for today.
    @Test func aPromiseSaysItsForTodayAndWhen() async throws {
        let promise = { (time: String?, day: String, late: Int?) in
            try await item(
                kind: "promise", type: nil, text: "Call Leo", label: "Promise · Fri", daysLate: late,
                dueOn: Self.today, time: time, day: day)
        }
        let tonight = try await promise("19:00", Self.today, nil)
        #expect(tonight.bubbleEyebrow(on: Self.today) == "Promise · Today, 7 PM")
        #expect(tonight.bubbleLabel(on: Self.today) == nil)
        #expect(try await promise(nil, Self.today, nil).bubbleEyebrow(on: Self.today) == "Promise · Today")
        #expect(try await promise(nil, "2027-01-01", nil).bubbleEyebrow(on: Self.today) == "Promise · Fri")
        #expect(try await promise(nil, "2026-12-29", 1).bubbleLabel(on: Self.today) == "1 day late")
    }

    // Spec 004, "The words on a bubble": "Catch up", with the suggestion under it, marked as Nudge's unless the words
    // are yours. Break: the suggestion as the title, the friend's name twice, or Nudge beside your own words.
    @Test func theBubbleSaysCatchUpWithTheSuggestionUnderIt() async throws {
        let asked = try await item()
        #expect(asked.bubbleTitle == "Catch up")
        #expect(asked.bubbleLine == "Ask about the new job")
        #expect(asked.nudgeSays)
        #expect(asked.bubbleLabel(on: Self.today) == "Due today")
        #expect(try await item(label: "Rhythm · due Fri").bubbleLabel(on: Self.today) == "Due Fri")
        let yours = try await item(text: "Tell Leo about Sunday", writtenBy: "you")
        #expect(yours.bubbleLine == "Tell Leo about Sunday")
        #expect(!yours.nudgeSays)
        // Anything else keeps its own words.
        let song = try await item(type: "just_in_time", text: "Send Leo a song", label: "Nudge · today only")
        #expect(song.bubbleTitle == "Send Leo a song")
        #expect(!song.nudgeSays)
    }

    // Spec, "Stars": what you do is still open, and the biggest kinds are 40. Break: the suggestion's own 10 shown, as
    // if only a text counted, or "Up to" on a nudge that says what to do.
    @Test func theStarsAreTheMostItCanAdd() async throws {
        #expect(try await item().starsUpTo == 40)
        #expect(try await item(type: "just_in_time", label: "Nudge · today only").starsUpTo == nil)
    }

    // Spec, "Stars": Text and Think of them 10, Call and Play 20, Give, Help and Meet up 40.
    @Test func eachKindIsWorthItsStars() {
        #expect(
            CountsAs.worth
                == [.text: 10, .thinkOfThem: 10, .call: 20, .play: 20, .give: 40, .help: 40, .meetUp: 40])
    }
}
