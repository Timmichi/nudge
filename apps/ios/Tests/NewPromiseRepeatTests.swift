import NudgeUI
import Testing

@testable import Nudge

/// A new promise that repeats (specs/016-repeats, rule 1): Gym with Priya and Sam from Sunday, Dec 28, 2036.
@MainActor struct NewPromiseRepeatTests {
    private static let sunday = "2036-12-28"
    private static let wednesday = "2036-12-31"
    private static let gym = PromiseCalls.Fields(
        text: " Gym ", details: "Leg day.", countsAs: .meetUp, day: sunday, time: "18:00", place: "Main St",
        friendIds: ["priya", "sam"])
    private static let everySunday = RepeatPick(every: .week, weekdays: [0], endsOn: "2037-03-01")

    private func promiseIt(
        _ fields: PromiseCalls.Fields, first: PromiseCalls.Fields? = nil, _ repeats: RepeatEdit,
        _ answers: [FakeServer.Answer]
    ) async throws -> (made: Bool, FakeServer) {
        let (store, server) = await StopRepeatingTests.store(StopRepeatingTests.today([]), then: answers)
        let pick = try #require(repeats.pick)
        let answer = await RegularCalls.makeNew(
            store.api, actionId: "a1", fields, first: first, repeats: pick.sent(from: fields.day),
            reminder: .pings([.init(day: "2036-12-27", time: "09:00")]))
        if case .saved(true) = answer { return (true, server) }
        return (false, server)
    }

    private func edit(_ pick: RepeatPick, words: String = "Every Sun") -> RepeatEdit {
        RepeatEdit(pick, words: words, day: Self.sunday, startsOn: Self.sunday, times: [])
    }

    // Everything on the card goes with the repeat, its reminder counted back from the day. Break: details, place or a
    // friend left off every date, or a ping sent for the one day it was picked on.
    @Test func promiseItSendsAllOfTheCard() async throws {
        let (made, server) = try await promiseIt(
            Self.gym, edit(Self.everySunday), [.json(.created, StopRepeatingTests.regular)])
        #expect(made)
        #expect(
            server.changes == [
                #"POST /v1/regulars {"countsAs":"meet_up","details":"Leg day.","friendIds":["priya","sam"],"#
                    + #""makes":"promise","place":"Main St","remind":{"on":true,"pings":[{"daysBefore":1,"#
                    + #""time":"09:00"}]},"repeat":{"endsOn":"2037-03-01","every":"week","startsOn":"2036-12-28","#
                    + #""weekdays":[0]},"text":"Gym","time":"18:00"}"#
            ])
    }

    // An earlier try with no answer had made it: the words and day changed since then go to that repeat, and its reminder
    // stays the day before, as it was sent. Break: every date with the first try's words, on its weekday, or reminding 4
    // days before.
    @Test func aResendChangesWhatAnEarlierTryMade() async throws {
        var now = Self.gym
        now.text = "Swim"
        now.day = Self.wednesday
        let (made, server) = try await promiseIt(
            now, first: Self.gym, edit(RepeatPick(every: .week, weekdays: [0])).moved(to: Self.wednesday),
            [.json(.ok, StopRepeatingTests.regular), .json(.ok, StopRepeatingTests.regular)])
        #expect(made)
        #expect(server.changes.first?.contains(#""pings":[{"daysBefore":1,"time":"09:00"}]"#) == true)
        #expect(
            server.changes.last
                == #"PATCH /v1/regulars/r1 {"repeat":{"every":"week","startsOn":"2036-12-31","weekdays":[3]},"text":"Swim"}"#
        )
    }

    // Every week takes its day from the card's day, and Custom's days are picked by hand. Break: a card moved to
    // Wednesday still promising every Sunday, or Monday and Friday changed into Wednesday.
    @Test func theRepeatGoesWithTheDay() {
        let weekly = edit(Self.everySunday).moved(to: Self.wednesday)
        #expect(weekly.pick == RepeatPick(every: .week, weekdays: [3], endsOn: "2037-03-01"))
        #expect(weekly.words == "Every week")
        let custom = edit(RepeatPick(every: .week, weekdays: [1, 5]), words: "Mon, Fri").moved(to: Self.wednesday)
        #expect(custom.pick == RepeatPick(every: .week, weekdays: [1, 5]))
        #expect(custom.words == "Mon, Fri")
    }

    // A card moved past the day its repeat ends drops that end, which the server refuses. Break: a Promise it that
    // can't go through, with nothing on the card saying why.
    @Test func anEndBeforeTheFirstDateGoes() {
        let past = edit(RepeatPick(every: .day, endsOn: Self.sunday), words: "Every day").moved(to: Self.wednesday)
        #expect(past.pick == RepeatPick(every: .day))
        #expect(past.words == "Every day")
        // Custom's first date can be days after the card's.
        var custom = edit(RepeatPick(every: .week, weekdays: [1], endsOn: "2037-01-02")).moved(to: Self.wednesday)
        custom.answered(.init(words: "Every Mon", firstDay: "2037-01-05", line: ""))
        #expect(custom.pick == RepeatPick(every: .week, weekdays: [1]))
    }

    // "Call Mom, every day at 8 AM", made at 6 PM: today's ping has passed, and every later date still has one. Break:
    // Remind me goes off for all of them.
    @Test func pingsPassedTodayStillComeOnLaterDates() {
        #expect(NewReminder.shownOn(on: true, picked: nil, defaults: [], repeats: true))
        #expect(NewReminder.from(on: true, picked: nil, defaults: [], repeats: true) == .on)
        #expect(NewReminder.from(on: false, picked: nil, defaults: [], repeats: true) == .off)
    }

    // A repeat reminds you from 7 days before to its day. Break: a ping dropped without a word.
    @Test func aPingARepeatCantHoldIsRefused() {
        #expect(NewReminder.pings([.init(day: "2036-12-20", time: "09:00")]).forEveryDate(Self.sunday) == nil)
        #expect(NewReminder.off.forEveryDate(Self.sunday)?.on == false)
    }
}
