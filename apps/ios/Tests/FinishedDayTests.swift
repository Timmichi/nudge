import Foundation
import HTTPTypes
import NudgeUI
import Testing

@testable import Nudge

/// What GET /today's `finished` says after the check-in (specs/008-stars-streak, "Finishing the check-in"), the dark
/// chip's words and the pip chip's rows from it, and telling the server it showed.
@MainActor struct FinishedDayTests {
    private let clock = ManualClock()

    private static let monday = FinishedDay(
        day: "2026-12-14", cleared: true, streak: (41, 42),
        pips: [.init(friendId: "priya", from: 3, to: 4), .init(friendId: "gone", from: 2, to: 1)])

    // The dark chip's words (frames `· still` and `UpNext/missed day`). Break: the day's name or the streak missing,
    // the missed words on a cleared day, or "keep your streak" when the miss ended it.
    @Test func theDarkChipSaysWhatTheDayCameTo() {
        #expect(Self.monday.chipTitle == "Monday cleared")
        let missed = FinishedDay(day: "2026-12-14", cleared: false, streak: (41, 41), pips: [])
        #expect(missed.chipTitle == "Monday missed · clear today to keep your streak")
        let none = FinishedDay(day: "2026-12-14", cleared: false, streak: (0, 0), pips: [])
        #expect(none.chipTitle == "Monday missed")
        let ended = FinishedDay(day: "2026-12-14", cleared: false, streak: (41, 0), pips: [])
        #expect(ended.chipTitle == "Monday missed")
    }

    // GET /today's `finished` reaches the board as the server sends it, with `streak.lost` saying the streak ended;
    // the app then tells the server it showed (POST /check-in/finished/seen with the day). Break: from and to swapped,
    // the field dropped, or the seen call sent to the wrong place or without its day.
    @Test func todayReadsTheMomentAndSaysItShowed() async throws {
        let today = FakeServer.Answer.json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"#
                + #""days":[{"date":"2026-12-15","name":"Tue","bubbles":[],"friends":[],"done":0,"total":0}],"#
                + #""streak":{"days":0,"state":"none","monthRing":false,"wentUp":null,"#
                + #""lost":{"on":"2026-12-14","from":41,"best":41}},"#
                + #""finished":{"day":"2026-12-14","cleared":false,"streak":{"from":41,"to":0},"#
                + #""pips":[{"friendId":"priya","from":3,"to":2}]}}"#)
        let transport = FakeServer([today, .json(.noContent, ""), .offline])
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }), clock: clock)
        await store.load()
        let finished = try #require(store.board?.finished)
        #expect(
            finished
                == FinishedDay(
                    day: "2026-12-14", cleared: false, streak: (41, 0),
                    pips: [.init(friendId: "priya", from: 3, to: 2)]))
        #expect(await store.finishedShown("2026-12-14"))
        #expect(transport.requests.last?.path == "/v1/check-in/finished/seen")
        let body = try JSONDecoder().decode([String: String].self, from: Data(transport.bodies[1].utf8))
        #expect(body == ["day": "2026-12-14"])
        // One that doesn't get through says so (it plays again on a later open).
        #expect(await !store.finishedShown("2026-12-14"))
    }

    // "Map friendId to the friends list; skip one you can't find." The chip is a label, so it keeps the saved name.
    // Break: a deleted friend shown with no name, or the emoji taken off the label.
    @Test func pipRowsAreFriendsStillOnTheList() {
        let rows = Self.monday.pipRows { $0 == "priya" ? (name: "Priya ❤️", photo: nil) : nil }
        #expect(rows.map { "\($0.name) \($0.from) \($0.to)" } == ["Priya ❤️ 3 4"])
    }
}
