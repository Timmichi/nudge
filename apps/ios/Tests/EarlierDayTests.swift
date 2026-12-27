import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// What "I did it earlier" says about the picked day before you save it (specs/008-stars-streak, "The flame" and
/// "Logging an earlier day"; board b2). Leo is due every 2 weeks, last on Wed, Dec 30, and the flame is at 22.
struct EarlierDayTests {
    private func note(
        _ day: String, today: String, late: Int, rhythm: Int? = 14, state: FlameState = .paused, others: Int = 0
    ) -> String {
        let all =
            [Flame.Late(friendId: "leo", daysLate: late)] + (0..<others).map { .init(friendId: "\($0)", daysLate: 1) }
        return EarlierDay.note(
            day, today: today, late: late, rhythmDays: rhythm, flame: Flame(state: state, late: all),
            flameDays: state == .out ? 0 : 22
        ).words
    }

    // Board b2, on Thu, Dec 31. Break: a day off, so Wednesday, the due day itself, is called late or gives 22 or 24.
    @Test func wednesdayWasOnTimeAndBringsTheFlameTo23() {
        #expect(note("2026-12-30", today: "2026-12-31", late: 1) == "That’s on time. Your flame goes to 23.")
        #expect(note("2026-12-25", today: "2026-12-31", late: 1) == "That’s on time. Your flame goes to 23.")
    }

    // "The miss goes if the day picked was on time. A day late, and the miss stays." Break: Thursday called on time.
    @Test func aLateDayStillCountsAsAMiss() {
        #expect(
            note("2026-12-31", today: "2027-01-02", late: 3, state: .out)
                == "That’s 1 day late, so it still counts as a miss.")
        #expect(
            note("2027-01-01", today: "2027-01-02", late: 3, state: .out)
                == "That’s 2 days late, so it still counts as a miss.")
    }

    // The phone can't know the number when the flame is out, when Mia is late too, when Leo has been late for two days,
    // or when he'd be due again already. Break: a number promised that the server then doesn't give.
    @Test func noNumberIsPromisedThatOnlyTheServerKnows() {
        let counts = "That’s on time. Save it and Nudge counts your flame again."
        #expect(note("2026-12-30", today: "2027-01-02", late: 3, state: .out) == counts)
        #expect(note("2026-12-30", today: "2026-12-31", late: 1, others: 1) == counts)
        #expect(note("2026-12-30", today: "2027-01-01", late: 2) == counts)
        #expect(note("2026-12-26", today: "2026-12-31", late: 1, rhythm: 5) == counts)
        #expect(note("2026-12-30", today: "2026-12-31", late: 1, rhythm: nil) == counts)
    }

    // Nudge's day starts at 3 AM (rules/day.ts), and the server saves today by it. Break: at 1 AM on Dec 27 the picked
    // tile says Dec 27 and the catch-up lands on Dec 26.
    @Test func afterMidnightTodayIsStillTheDayBefore() throws {
        let one = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 1)))
        #expect(CaughtUpSheet.today(from: one) == "2026-12-26")
        #expect(CaughtUpSheet.today(from: one.addingTimeInterval(3 * 3600)) == "2026-12-27")
    }
}

/// "I did it earlier" on a promise whose day has gone by (specs/008-stars-streak, "Logging an earlier day"). Today is Wed,
/// Dec 30.
@MainActor struct EarlierPromiseTests {
    private static func today(promisedFor day: String, late: (days: Int, doneFrom: String)?) -> String {
        let late = late.map { #""daysLate":\#($0.days),"doneFrom":"\#($0.doneFrom)","# } ?? ""
        let promise =
            #"{"id":"call","kind":"promise","nudgeType":null,"text":"Call Mom","details":"","countsAs":"call","#
            + #""stars":20,"day":"\#(day)","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"\#(day)","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,\#(late)"#
            + #""friends":[{"id":"mom","shortName":"Mom","state":"open","doneOn":null}]}"#
        return #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-30","name":"Wed","#
            + #""bubbles":[\#(promise)],"friends":[],"done":0,"total":1}],"#
            + #""stars":{"total":340,"week":240,"weekLimit":400},"toSettle":null}"#
    }

    private static let kept =
        #"{"bubble":{"id":"call","kind":"promise","nudgeType":null,"text":"Call Mom","details":"","countsAs":"call","#
        + #""stars":20,"day":"2026-12-28","time":null,"state":"done","label":"Promise","line":null,"place":null,"#
        + #""firstDay":"2026-12-28","keptYourWord":true,"bonusStars":10,"makesUpForBubbleId":null,"friends":[]},"#
        + #""stars":{"kind":20,"keptYourWord":10,"noneBecause":null},"starTotal":370,"changeId":"change-1","#
        + #""rhythmRenewed":[{"friendId":"mom","shortName":"Mom","nextDueOn":"2027-01-04"}],"stillWant":null,"#
        + #""streak":{"days":23,"wentUp":{"from":22,"to":23,"milestone":null}}}"#

    private func onItsCard(
        _ server: FakeServer, clock: ManualClock = ManualClock(), _ check: (UIView, TodayStore) async throws -> Void
    ) async throws {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        let store = TodayStore(api: api, clock: clock, retryPause: .zero)
        await store.load()
        let promise = try #require(store.board?.days.first?.open.first?.promise)
        let card = TodaySheetView(
            sheet: .card(.edit(promise)), store: store, photos: ContactPhotos(), friends: FriendsStore(api: api))
        try await VoiceOver.onScreen(card) { try await check($0, store) }
    }

    // Called Mom on Monday as promised, forgot to tick it, says so on Wednesday: the call counts on Monday. Break: a
    // late promise with no way to say so, the day left out of what's sent (the call counts today and the miss stays),
    // Monday called late, or nothing said about the flame coming back.
    @Test func aLatePromiseIsKeptOnTheDayYouPick() async throws {
        let server = FakeServer([])
        server.today = .json(.ok, Self.today(promisedFor: "2026-12-28", late: (2, "2026-12-24")))
        let clock = ManualClock()
        try await onItsCard(server, clock: clock) { view, store in
            #expect(try await VoiceOver.find("I did it earlier", in: view).accessibilityActivate())
            _ = try await VoiceOver.find("When did you catch up?", in: view)
            // Yesterday comes picked, a day after the promise's own.
            _ = try await VoiceOver.find("That’s 1 day late, so it still counts as a miss.", in: view)
            let days = VoiceOver.read(in: view).filter { $0.contains("December") }
            #expect(days.count == 6, "Up to 6 days back: \(days)")
            #expect(try await VoiceOver.find("Monday, December 28", in: view).accessibilityActivate())
            _ = try await VoiceOver.find("That’s on time. Save it and Nudge counts your flame again.", in: view)
            server.then(.json(.ok, Self.kept), for: "/v1/bubbles/call/done")
            #expect(try await VoiceOver.find("Save", in: view).accessibilityActivate())
            #expect(await eventually { store.pill != nil })
            #expect(store.pill?.kind == .done(.call, "Mom", stars: 20, keptYourWord: 10))
            let sent = try #require(
                zip(server.requests, server.bodies).first { $0.0.path == "/v1/bubbles/call/done" }?.1)
            let body = try #require(try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: String])
            #expect(body["day"] == "2026-12-28")
            // Once Undo is gone.
            await clock.waitForSleepers(2)
            clock.advance(by: NudgeMotion.undoWindow)
            await store.renewing?.value
            #expect(store.pill?.kind == .renewed("Your flame is at 23 · Mom is due Jan 4"))
        }
    }

    // Made on Sunday for Monday: a promise can't be kept before you made it, so the days stop at Sunday. Break: Saturday
    // offered, which the server refuses.
    @Test func noDayBeforeYouMadeThePromise() async throws {
        let server = FakeServer([])
        server.today = .json(.ok, Self.today(promisedFor: "2026-12-28", late: (2, "2026-12-27")))
        try await onItsCard(server) { view, _ in
            #expect(try await VoiceOver.find("I did it earlier", in: view).accessibilityActivate())
            _ = try await VoiceOver.find("When did you catch up?", in: view)
            let days = VoiceOver.read(in: view).filter { $0.contains("December") }
            #expect(days == ["Tuesday, December 29", "Monday, December 28", "Sunday, December 27"])
        }
    }

    // Once late: on its own day there is nothing earlier to say. Break: the button on every promise, which the server
    // then refuses.
    @Test func aPromiseForTodayDoesntAsk() async throws {
        let server = FakeServer([])
        server.today = .json(.ok, Self.today(promisedFor: "2026-12-30", late: nil))
        try await onItsCard(server) { view, _ in
            _ = try await VoiceOver.find("Already showed up", in: view)
            #expect(!VoiceOver.read(in: view).contains("I did it earlier"))
        }
    }
}
