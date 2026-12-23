import Foundation
import HTTPTypes
import Testing

@testable import Nudge

/// Settings → Recently deleted (specs/005-promises, "The API": GET /recently-deleted `{ promises, friends }` with
/// `deletedAt` and `wipedOn`; restore and Delete now per kind). F11 adds `reminders` (specs/012-reminders, spec 11).
@MainActor struct RecentlyDeletedTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ transport: StubTransport) -> RecentlyDeletedStore {
        RecentlyDeletedStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    private static let list =
        #"{"promises":[{"id":"p1","kind":"promise","nudgeType":null,"text":"Text them","details":"","#
        + #""sentence":"Text Noah","shortSentence":"Text Noah","#
        + #""countsAs":"meet_up","stars":80,"day":"2026-12-20","time":null,"state":"open","label":"Promise","#
        + #""line":null,"place":null,"firstDay":"2026-12-20","keptYourWord":true,"bonusStars":40,"#
        + #""makesUpForBubbleId":null,"friends":[{"id":"f2","shortName":"Noah","state":"open","doneOn":null}],"#
        + #""deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"}],"#
        + #""friends":[{"id":"f1","firstName":"Sam","middleName":null,"lastName":"Lee","shortName":"Sam","#
        + #""contactId":null,"rhythmDays":14,"birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"#
        + #""status":"Rhythm due Dec 20","nudgesADay":1,"birthdayNudges":true,"deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"}],"#
        + #""reminders":[{"id":"r1","friendId":null,"what":"Call the dentist","details":"","happensOn":null,"#
        + #""day":"2026-12-14","pings":[],"promiseId":null,"on":true,"done":false,"#
        + #""deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"},"#
        + #"{"id":"r2","friendId":"f1","what":"Ask Sam about the trip","details":"","happensOn":null,"#
        + #""day":"2026-12-14","pings":[],"promiseId":null,"on":true,"done":false,"#
        + #""deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"},"#
        + #"{"id":"r3","friendId":"f1","what":"Book Sam's train","details":"","happensOn":null,"#
        + #""day":"2026-12-14","pings":[],"promiseId":null,"on":true,"done":false,"#
        + #""deletedAt":"2026-12-07T09:00:00.000Z","wipedOn":"2027-01-06"}],"#
        + #""notes":[{"id":"n1","day":"2026-12-07","title":"Camping plan","firstWords":"Big Basin","#
        + #""deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"},"#
        + #"{"id":"n2","day":"2026-12-06","firstWords":"Noah has a cold","#
        + #""deletedAt":"2026-12-08T20:00:00.000Z","wipedOn":"2027-01-07"}]}"#

    // Break: a list that hides who a deleted promise was with, or names them apart from the server's line ("Text them
    // with Noah"; docs/copy.md, "Names in sentences"), or the day it goes for good; or a deleted reminder
    // missing, so it can't be brought back (spec 11: "A deleted reminder waits 30 days in Settings › Recently deleted").
    // A reminder deleted with its friend comes back with them, so it isn't listed alone (restored alone it would show
    // nowhere); one deleted on its own the day before stays listed, as restoring the friend wouldn't bring it back.
    @Test func listsFriendsPromisesAndRemindersWithTheirWipeDay() async {
        let deleted = store(StubTransport(json: Self.list))
        await deleted.load()
        guard case .loaded(let promises, let friends, let reminders, let notes) = deleted.state else {
            Issue.record("expected the list, got \(deleted.state)")
            return
        }
        #expect(promises.map(\.title) == ["Text Noah"])
        #expect(friends.map(\.title) == ["Sam Lee"])
        #expect(friends.first?.line.hasSuffix("gone for good Jan 7") == true)
        #expect(reminders.map(\.title) == ["Call the dentist", "Book Sam's train"])
        // A deleted note (spec 015, item 9) by its day, whether or not the server still sends a title.
        #expect(notes.map(\.title) == ["Monday, Dec 7", "Sunday, Dec 6"])
    }

    // Break: a friend's Restore or Delete now sent to the promise routes (404, so it looks like nothing happened), or
    // the other way round.
    @Test func eachKindGoesToItsOwnRoutes() async {
        let friend = DeletedThing(
            kind: .friend, thingId: "f1", title: "Sam Lee", deletedAt: .now, wipedOn: "2027-01-07")
        let promise = DeletedThing(
            kind: .promise, thingId: "p1", title: "Dinner", deletedAt: .now, wipedOn: "2027-01-07")
        let reminder = DeletedThing(
            kind: .reminder, thingId: "r1", title: "Call the dentist", deletedAt: .now, wipedOn: "2027-01-07")
        let note = DeletedThing(
            kind: .note, thingId: "n1", title: "Monday, Dec 7", deletedAt: .now, wipedOn: "2027-01-07")

        let restoring = StubTransport(json: #"{"error":"unused"}"#)
        _ = await store(restoring).restore(friend)
        _ = await store(restoring).restore(promise)
        _ = await store(restoring).restore(reminder)
        _ = await store(restoring).restore(note)
        let restored = restoring.requests.filter { $0.method == .post }.map(\.path)
        #expect(
            restored == [
                "/v1/friends/f1/restore", "/v1/bubbles/p1/restore", "/v1/reminders/r1/restore",
                "/v1/notes/one/n1/restore",
            ])

        let wiping = StubTransport(status: .noContent, json: "")
        #expect(await store(wiping).deleteNow(friend))
        #expect(await store(wiping).deleteNow(promise))
        #expect(await store(wiping).deleteNow(reminder))
        #expect(await store(wiping).deleteNow(note))
        let wiped = wiping.requests.filter { $0.method == .delete }.map(\.path)
        #expect(
            wiped == [
                "/v1/recently-deleted/friends/f1", "/v1/recently-deleted/bubbles/p1",
                "/v1/recently-deleted/reminders/r1", "/v1/recently-deleted/notes/one/n1",
            ])
    }

    // Break: a note restored here missing from the Notes tab until the list is read whole again.
    @Test func aRestoredNoteGoesBackToNotes() async {
        let deleted = store(StubTransport(json: #"{"id":"n1","day":"2026-12-07","version":"v1","lines":[]}"#))
        var back: [String] = []
        deleted.noteRestored = { back.append($0.id) }
        let note = DeletedThing(
            kind: .note, thingId: "n1", title: "Monday, Dec 7", deletedAt: .now, wipedOn: "2027-01-07")
        #expect(await deleted.restore(note))
        #expect(back == ["n1"])
    }

    // Break: a wipe day read as a moment and moved a day by the phone's time zone.
    @Test func theWipeDayIsTheCalendarDay() {
        #expect(DeletedThing.monthDay("2027-01-07") == "Jan 7")
    }
}
