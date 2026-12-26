import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// How a saved promise repeats, changed from its card (specs/016-repeats, rules 1 and 7): Gym with Priya on Sunday,
/// Dec 28, at 6 PM, reminded at 5 PM. Years ahead, as a ping before now is gone.
@MainActor struct PromiseRepeatTests {
    private let clock = ManualClock()
    private static let day = "2036-12-28"
    private static let once = StopRepeatingTests.gym("p1", day)
        .replacingOccurrences(of: #""repeat":{"words":"Every Tue","regularId":"r1"},"#, with: #""repeat":null,"#)
        .replacingOccurrences(
            of: #""friend":null"#,
            with: #""friend":null,"reminder":{"id":"rem1","friendId":"priya","what":"Gym","details":"","#
                + #""happensOn":"2036-12-28","day":"2036-12-28","pings":[{"day":"2036-12-28","time":"17:00","#
                + #""sent":false}],"promiseId":"p1","on":true,"done":false}"#)
    private static let gym = StopRepeatingTests.gym("p1", day)
    private static func board(_ later: [String]) -> FakeServer.Answer {
        StopRepeatingTests.today([], later: later, days: ("2036-12-22", day))
    }
    private static let regular = StopRepeatingTests.regular
        .replacingOccurrences(of: #""words":"Every Tue""#, with: #""words":"Tue, Thu""#)
        .replacingOccurrences(of: #""weekdays":[2]"#, with: #""weekdays":[2,4]"#)
    private static let saved = FakeServer.Answer.json(.ok, regular)
    /// Coming up with only the repeat in its list: none of its dates is `p1`.
    private static let comingUp = FakeServer.Answer.json(
        .ok,
        #"{"days":[],"months":[],"noDayYet":[],"repeating":[\#(regular.dropFirst(11).dropLast(12))]}"#)
    private static let tuesdayAndThursday = RepeatPick(every: .week, weekdays: [2, 4])
    private static let changed =
        #"PATCH /v1/regulars/r1 {"repeat":{"every":"week","startsOn":"2036-12-23","weekdays":[2,4]}}"#

    /// The card of `bubble` open, with the time changed first when there's one, then ✓ on the tray.
    private func pick(
        _ bubble: String, time: String? = nil, then answers: [FakeServer.Answer]
    ) async throws -> (store: TodayStore, server: FakeServer, problem: String?) {
        let (store, server) = await StopRepeatingTests.store(Self.board([bubble]), then: answers, clock: clock)
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        store.sheet = .card(.edit(promise))
        if let time {
            let edits = store.editing(
                "p1", promise: true, from: .init(promise), repeating: promise.repeats == nil ? nil : promise)
            var fields = edits.shown
            fields.time = time
            edits.change(fields)
        }
        let problem = await store.saveRepeat(
            Self.tuesdayAndThursday, startsOn: promise.repeats == nil ? Self.day : "2036-12-23", of: promise,
            actionId: "a1")
        return (store, server, problem)
    }

    // A promise that starts to repeat becomes the first date, with all it had, and its card stays open as a date of the
    // repeat. Break: its reminder left out, so the next dates ping at the usual time; a second promise made beside it;
    // or the next change to the card not asking for which dates.
    @Test func aSavedPromiseBecomesTheFirstDate() async throws {
        let (store, server, problem) = try await pick(
            Self.once, then: [Self.saved, Self.board([Self.gym]), Self.comingUp])
        #expect(problem == nil)
        #expect(
            server.changes == [
                #"POST /v1/regulars {"countsAs":"meet_up","friendIds":["priya"],"fromBubbleId":"p1","makes":"promise","#
                    + #""remind":{"on":true,"pings":[{"daysBefore":0,"time":"17:00"}]},"repeat":{"every":"week","#
                    + #""startsOn":"2036-12-28","weekdays":[2,4]},"text":"Gym","time":"18:00"}"#
            ])
        #expect(store.sheet != nil)
        #expect(store.inPlace["p1"]?.repeating?.repeats?.regularId == "r1")
    }

    // The repeat is made from what the card says, so a new time still on its way is saved first. Break: every date at the
    // old time.
    @Test func aChangeOnItsWayGoesFirst() async throws {
        let later = Self.once.replacingOccurrences(of: #""time":"18:00""#, with: #""time":"19:00""#)
        let (_, server, problem) = try await pick(
            Self.once, time: "19:00",
            then: [
                .json(.ok, #"{"bubble":\#(later),"changeId":null}"#), Self.board([later]), Self.saved,
                Self.board([Self.gym]), Self.comingUp,
            ])
        #expect(problem == nil)
        #expect(server.changes.count == 2)
        #expect(server.changes.last?.contains(#""text":"Gym","time":"19:00""#) == true)
    }

    // Tried with no signal, then again with other days: the first try had made it, so it's changed to the days picked
    // since. Break: a card saying it saved Tue and Thu while it repeats every Tuesday.
    @Test func anotherTryWithOtherDaysChangesIt() async throws {
        let (_, server, problem) = try await pick(
            Self.once,
            then: [.json(.ok, StopRepeatingTests.regular), Self.saved, Self.board([Self.gym]), Self.comingUp])
        #expect(problem == nil)
        #expect(
            server.changes.last
                == #"PATCH /v1/regulars/r1 {"repeat":{"every":"week","startsOn":"2036-12-28","weekdays":[2,4]}}"#)
    }

    // A promise moved from Dec 10, where it had pinged: only its ping still to come can go with the repeat. Break: a
    // promise that can't be made to repeat, for a ping its card doesn't show.
    @Test func aPingSentLongBeforeStaysBehind() async throws {
        let moved = Self.once.replacingOccurrences(
            of: #""pings":["#, with: #""pings":[{"day":"2036-12-10","time":"09:00","sent":true},"#)
        let (_, server, problem) = try await pick(
            moved, then: [Self.saved, Self.board([Self.gym]), Self.comingUp])
        #expect(problem == nil)
        #expect(server.changes.first?.contains(#""pings":[{"daysBefore":0,"time":"17:00"}]"#) == true)
    }

    // Rule 7: a new repeat goes to the repeat with nothing asked, and the card's other changes keep waiting for the
    // question. Break: sent for this date, the new time sent or lost with it, or the start day moved to this date.
    @Test func aChangedRepeatLeavesTheOtherChangesWaiting() async throws {
        let (store, server, problem) = try await pick(
            Self.gym, time: "19:00", then: [Self.saved, Self.board([Self.gym]), Self.comingUp])
        #expect(problem == nil)
        #expect(server.changes == [Self.changed])
        #expect(store.inPlace["p1"]?.shown.time == "19:00")
        store.sheet = nil
        try await clock.until { store.sheet != nil }
        #expect(store.sheet?.id == "change-repeat-p1")
    }

    // A repeat that no longer names the card's date takes that date away: the card closes, says so, and a change it held
    // goes to every date, as there's nothing else it could be for. Break: a card open on a promise that's gone, or the
    // new time lost.
    @Test func aDateItNoLongerNamesClosesItsCard() async throws {
        let (store, server, problem) = try await pick(
            Self.gym, time: "19:00",
            then: [Self.saved, Self.board([]), Self.comingUp, Self.saved, Self.board([])])
        #expect(problem == nil)
        #expect(store.sheet == nil)
        #expect(store.pill?.kind == .note("Repeat changed", detail: "Tue, Thu"))
        try await clock.until { store.inPlace.isEmpty }
        #expect(server.changes == [Self.changed, #"PATCH /v1/regulars/r1 {"time":"19:00"}"#])
    }

    // With no signal the tray says so and stays, and so does what the card holds. Break: the tray closing as if saved,
    // or the new time gone.
    @Test func aRepeatThatCouldntSaveKeepsTheCard() async throws {
        let (store, _, problem) = try await pick(Self.gym, time: "19:00", then: [.offline, .offline, .offline])
        #expect(problem == "Couldn't save · Try again")
        #expect(store.sheet != nil)
        #expect(store.inPlace["p1"]?.shown.time == "19:00")
    }

    // The tray's words are the server's ("Every day · was Never", frame 2), with the clock times asked for; without
    // them, the pill's. Break: a repeat reminding you said not to, or a blank row with no signal.
    @Test func theTraySaysWhatThePreviewAnswers() async throws {
        let line = "Pings at 5 PM every day, starting Sun, Dec 28."
        let (store, server) = await StopRepeatingTests.store(
            Self.board([Self.once]),
            then: [.json(.ok, #"{"words":"Every day","firstDay":"2036-12-28","line":"\#(line)"}"#), .offline])
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        var edit = try #require(await store.repeatEdit(promise, day: Self.day, reminder: promise.reminder))
        #expect(edit.detail == "Never")
        for (pick, words) in [(RepeatPick(every: .day), "Every day"), (Self.tuesdayAndThursday, "Custom")] {
            edit.choose(pick)
            edit.answered(await RegularCalls.preview(store.api, pick, startsOn: edit.startsOn, times: edit.times))
            #expect(edit.detail == "\(words) · was Never")
            #expect(edit.line == (words == "Every day" ? line : nil))
        }
        #expect(
            server.requests.suffix(2).map(\.path) == [
                "/v1/repeats/preview?every=day&startsOn=2036-12-28&times=17%3A00",
                "/v1/repeats/preview?every=week&weekdays=2&weekdays=4&startsOn=2036-12-28&times=17%3A00",
            ])
        edit.choose(nil)
        #expect(edit.detail == "Never")
        #expect(!edit.changed)
    }

    // On a repeat's last date, after its ping, the next date the server counts is past the end: opening the tray leaves
    // the end alone, and only a new pick can take it off. Break: a repeat that was to end today going on for good.
    @Test func openingTheTrayKeepsTheEnd() {
        let ending = RepeatPick(every: .week, weekdays: [0], endsOn: Self.day)
        var edit = RepeatEdit(ending, words: "Every Sun", day: Self.day, startsOn: "2036-12-07", times: ["17:00"])
        edit.answered(.init(words: "Every Sun", firstDay: "2037-01-04", line: ""))
        #expect(edit.first == Self.day)
        #expect(!edit.changed)
        edit.choose(RepeatPick(every: .day, endsOn: Self.day))
        edit.answered(.init(words: "Every day", firstDay: "2036-12-29", line: ""))
        #expect(edit.first == "2036-12-29")
    }
}
