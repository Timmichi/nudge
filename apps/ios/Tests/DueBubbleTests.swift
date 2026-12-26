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

    // "Any other promise never moves the due day", so promising a later day says what it costs. Break: a tap on
    // tomorrow that looks as if it saves the flame.
    @Test func promisingALaterDaySaysLeoWouldBeLate() async throws {
        #expect(try await item().promiseIsLate(on: Self.today) == "Leo is due today, so Leo would be late first.")
        #expect(
            try await item(label: "Rhythm · 2 days late", daysLate: 2).promiseIsLate(on: Self.today)
                == "Leo stays late until then.")
    }

    // Leo's bubble after you let go of a promise with him: he shows Drifting until you do something, but he isn't due,
    // so a promise for tomorrow makes nobody late. Break: "Leo is due today" said on a day he isn't.
    @Test func afterLettingGoNothingSaysLeoIsDue() async throws {
        let letGo = try await item(label: "Rhythm")
        #expect(letGo.bubbleTitle == "Catch up with Leo")
        #expect(letGo.dueLabel(on: Self.today) == nil)
        #expect(letGo.dueDetail(on: Self.today) == "Anything you do counts.")
        #expect(letGo.promiseIsLate(on: Self.today) == nil)
    }

    // Board a2: Leo's promise on the due day stands in for "Catch up with Leo" and says Due today. Break: any promise
    // for today called due, a promise ahead of its friend's due day called due, or its time lost with the small line.
    @Test func aPromiseSaysDueTodayOnlyWhenItStandsInForTheDueDay() async throws {
        let promise = { (due: String?, time: String?) in
            try await item(kind: "promise", type: nil, text: "Call Leo", label: "Promise", dueOn: due, time: time)
        }
        #expect(try await promise(Self.today, nil).dueLabel(on: Self.today) == "Due today")
        #expect(try await promise(Self.today, "18:30").dueLabel(on: Self.today) == "Due today · 6:30 PM")
        #expect(try await promise("2027-01-01", nil).dueLabel(on: Self.today) == nil)
        // One for Friday doesn't stand in for today's due day: only one dated up to that day does.
        let friday = try await item(
            kind: "promise", type: nil, text: "Call Leo", label: "Promise", dueOn: Self.today, day: "2027-01-01")
        #expect(friday.dueLabel(on: Self.today) == nil)
        #expect(try await promise(nil, "18:00").dueLabel(on: Self.today) == nil)
    }

    // Spec: "a small suggestion on Catch up with Leo, never its own bubble". Break: the suggestion as the title, the
    // contact's emoji in the sentence (docs/copy.md), "Maybe Ask", or "Maybe" put in front of your own words.
    @Test func theBubbleSaysCatchUpWithTheSuggestionUnderIt() async throws {
        let asked = try await item()
        #expect(asked.bubbleTitle == "Catch up with Leo")
        #expect(asked.bubbleLine == "Maybe ask about the new job")
        #expect(try await item(text: "FaceTime about the trip").bubbleLine == "Maybe FaceTime about the trip")
        #expect(try await item(text: "Tell Leo about Sunday", writtenBy: "you").bubbleLine == "Tell Leo about Sunday")
        #expect(try await item(text: "Leo's new job, ask him").bubbleLine == "Maybe Leo's new job, ask him")
        // Anything else keeps its own words.
        let song = try await item(type: "just_in_time", text: "Send Leo a song", label: "Nudge · today only")
        #expect(song.bubbleTitle == "Send Leo a song")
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
