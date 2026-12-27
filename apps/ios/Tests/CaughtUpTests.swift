import Foundation
import HTTPTypes
import NudgeUI
import Testing

@testable import Nudge

/// "We caught up" (specs/005-promises, "The API": POST /friends/:id/caught-up `{ id, countsAs, day?, text?, details? }`,
/// `day` today − 6 to today).
@MainActor struct CaughtUpTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private static let id = UUID(uuidString: "6F1C2A3B-4D5E-4F60-8A7B-9C0D1E2F3A4B")!

    private func store(_ transport: StubTransport) -> FriendsStore {
        FriendsStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    private static func answer(stars: Int) -> String {
        #"{"bubble":{"id":"b1","kind":"caught_up","nudgeType":null,"text":"Caught up","details":"","#
            + #""countsAs":"meet_up","stars":80,"day":"2026-12-09","time":null,"state":"done","label":"We caught up","#
            + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[]},"stars":{"kind":\#(stars),"keptYourWord":0},"#
            + #""starTotal":120,"changeId":"c1","rhythmRenewed":[],"stillWant":null}"#
    }

    // Break: sending `day` for today (the server's today may differ from the phone's after midnight), an empty
    // details line, or the kind's screen words instead of the API's value.
    @Test func sendsTheKindAndLeavesOutTodayAndEmptyDetails() async throws {
        let transport = StubTransport(status: .created, json: Self.answer(stars: 80))
        let made = await store(transport).caughtUp("f1", id: Self.id, countsAs: .meetUp, remember: "  ", day: nil)
        #expect(made == .init(bubbleId: "b1", changeId: "c1", kind: .meetUp, stars: 80))
        #expect(transport.requests.first?.path == "/v1/friends/f1/caught-up")
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: AnyHashable])
        #expect(sent == ["id": "6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b", "countsAs": "meet_up"])
    }

    // Break: dropping the picked day or what to remember, so a catch-up from Saturday counts today.
    @Test func sendsAnEarlierDayAndWhatToRemember() async throws {
        let transport = StubTransport(status: .created, json: Self.answer(stars: 40))
        _ = await store(transport).caughtUp(
            "f1", id: Self.id, countsAs: .call, remember: "Moving to Denver in March", day: "2026-12-05")
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: AnyHashable])
        #expect(sent["day"] as? String == "2026-12-05")
        #expect(sent["details"] as? String == "Moving to Denver in March")
    }

    // Break: treating only 201 as saved, or showing the kind picked on screen. A retry after a lost answer gets 200
    // with the catch-up as first saved ("Same id again: 200, as it is"): the pill must say what was saved (Meet up),
    // even if Call was picked before Save was tapped again.
    @Test func aRetryThatFindsItAlreadyMadeShowsWhatWasSaved() async {
        let transport = StubTransport(status: .ok, json: Self.answer(stars: 80))
        let made = await store(transport).caughtUp("f1", id: Self.id, countsAs: .call, remember: "", day: nil)
        #expect(made?.changeId == "c1")
        #expect(made?.kind == .meetUp)
        // Its 10 s of Undo started with the first try, so no Undo is offered.
        #expect(made?.earlier == true)
    }

    // Break: Undo taken back from whatever shows by then, so a tap as the next catch-up comes in undoes the wrong one, or
    // a second tap asking again and saying the undo failed.
    @Test func undoTakesBackTheCatchUpItsPillShowed() async throws {
        let transport = StubTransport(json: #"{"ok":true}"#)
        let friends = store(transport)
        friends.show(.init(bubbleId: "b1", changeId: "c1", kind: .meetUp, stars: 80), with: "Sam")
        let sam = try #require(friends.done)
        friends.show(.init(bubbleId: "b2", changeId: "c2", kind: .call, stars: 40), with: "Ava")
        friends.undo(sam)
        friends.undo(sam)
        for _ in 0..<100 where transport.requests.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(
            transport.requests.filter { $0.path?.hasSuffix("/undo") == true }.map(\.path) == ["/v1/bubbles/b1/undo"])
        #expect(friends.done?.name == "Ava")
    }

    // Break: an off-by-one offering a seventh day back (the server answers 400), or a day before the friend was added.
    @Test func offersTodayAndTheSixDaysBefore() throws {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        let today = try #require(gregorian.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12)))
        let days = CaughtUpSheet.days(from: today)
        #expect(days.map(\.words) == ["Today", "Yesterday", "Mon 7", "Sun 6", "Sat 5", "Fri 4", "Thu 3"])
        #expect(
            days.map(\.sent) == [
                nil, "2026-12-08", "2026-12-07", "2026-12-06", "2026-12-05", "2026-12-04", "2026-12-03",
            ])
        #expect(
            CaughtUpSheet.days(from: today, earliest: "2026-12-06").map(\.words) == [
                "Today", "Yesterday", "Mon 7", "Sun 6",
            ])
    }
}
