import Foundation
import HTTPTypes
import Testing

@testable import Nudge

/// Settings → Recently deleted (specs/005-promises, "The API": GET /recently-deleted `{ promises, friends }` with
/// `deletedAt` and `wipedOn`; restore and Delete now per kind). F11 adds `reminders`, not shown yet.
@MainActor struct RecentlyDeletedTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ transport: StubTransport) -> RecentlyDeletedStore {
        RecentlyDeletedStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    private static let list =
        #"{"promises":[{"id":"p1","kind":"promise","nudgeType":null,"text":"Dinner","details":"","#
        + #""countsAs":"meet_up","stars":80,"day":"2026-12-20","time":null,"state":"open","label":"Promise","#
        + #""line":null,"place":null,"firstDay":"2026-12-20","keptYourWord":true,"bonusStars":40,"#
        + #""makesUpForBubbleId":null,"friends":[{"id":"f2","shortName":"Noah","state":"open","doneOn":null}],"#
        + #""deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"}],"#
        + #""friends":[{"id":"f1","firstName":"Sam","middleName":null,"lastName":"Lee","shortName":"Sam","#
        + #""contactId":null,"rhythmDays":14,"birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"#
        + #""status":"Rhythm due Dec 20","nudgesADay":1,"birthdayNudges":true,"deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"}],"#
        + #""reminders":[]}"#

    // Break: a list that hides who a deleted promise was with, or the day it goes for good.
    @Test func listsFriendsAndPromisesWithTheirWipeDay() async {
        let deleted = store(StubTransport(json: Self.list))
        await deleted.load()
        guard case .loaded(let promises, let friends) = deleted.state else {
            Issue.record("expected the list, got \(deleted.state)")
            return
        }
        #expect(promises.map(\.title) == ["Dinner with Noah"])
        #expect(friends.map(\.title) == ["Sam Lee"])
        #expect(friends.first?.line.hasSuffix("gone for good Jan 7") == true)
    }

    // Break: a friend's Restore or Delete now sent to the promise routes (404, so it looks like nothing happened), or
    // the other way round.
    @Test func eachKindGoesToItsOwnRoutes() async {
        let friend = DeletedThing(
            kind: .friend, thingId: "f1", title: "Sam Lee", deletedAt: .now, wipedOn: "2027-01-07")
        let promise = DeletedThing(
            kind: .promise, thingId: "p1", title: "Dinner", deletedAt: .now, wipedOn: "2027-01-07")

        let restoring = StubTransport(json: #"{"error":"unused"}"#)
        _ = await store(restoring).restore(friend)
        _ = await store(restoring).restore(promise)
        let restored = restoring.requests.filter { $0.method == .post }.map(\.path)
        #expect(restored == ["/v1/friends/f1/restore", "/v1/bubbles/p1/restore"])

        let wiping = StubTransport(status: .noContent, json: "")
        #expect(await store(wiping).deleteNow(friend))
        #expect(await store(wiping).deleteNow(promise))
        let wiped = wiping.requests.filter { $0.method == .delete }.map(\.path)
        #expect(wiped == ["/v1/recently-deleted/friends/f1", "/v1/recently-deleted/bubbles/p1"])
    }

    // Break: a wipe day read as a moment and moved a day by the phone's time zone.
    @Test func theWipeDayIsTheCalendarDay() {
        #expect(DeletedThing.monthDay("2027-01-07") == "Jan 7")
    }
}
