import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A friend's row on Friends (specs/008-stars-streak, "The tag"; board "Friends · Who needs you"): the server's tag, and
/// one line saying what to do next (specs/003-friends, "The list"). The expected lines are the board's.
@MainActor struct FriendStandingTests {
    private func friend(
        _ standing: FriendStanding?, rhythm: Int? = 7, onBreak: FriendItem.Break? = nil,
        status: String = "Rhythm due Jan 5"
    ) -> FriendItem {
        FriendItem(
            id: "f1", name: "Leo", firstName: "Leo", middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: rhythm, birthday: nil, pips: 2, onBreak: onBreak, status: status, standing: standing)
    }

    // Break: "1 days late", a late friend's row showing the day that passed, or how late with nothing to do about it.
    @Test func aLateFriendsRowSaysHowLate() {
        #expect(friend(.init(tag: .farAway, daysLate: 4, dueOn: "2026-12-27")).rowLine() == "Catch up, 4 days late")
        #expect(friend(.init(tag: .drifting, daysLate: 1, dueOn: "2026-12-30")).rowLine() == "Catch up, 1 day late")
    }

    // Break: a due day shown with nothing to do about it.
    @Test func theRowSaysWhenTheyreDue() {
        #expect(friend(.init(tag: .due, dueOn: "2026-12-31")).rowLine() == "Catch up today")
        #expect(friend(.init(tag: .caughtUp, dueOn: "2027-01-05")).rowLine() == "Catch up by Jan 5")
        // Drifting because you let a promise go: nobody is late, so it names the next due day.
        #expect(friend(.init(tag: .drifting, dueOn: "2027-01-05")).rowLine() == "Catch up by Jan 5")
    }

    // Break: "Catch up" on a friend you promised a call, which leaves the promise open; or the promise named for someone
    // who has been late for longer than it, and needs a catch-up first.
    @Test func aPromiseIsTheNextStep() {
        let due = friend(.init(tag: .due, dueOn: "2026-12-31"))
        #expect(due.rowLine(.init(countsAs: .call, daysLate: 0)) == "Call today, you promised")
        #expect(friend(.init(tag: .onBreak)).rowLine(.init(countsAs: .text, daysLate: 0)) == "Text today, you promised")
        let late = friend(.init(tag: .drifting, daysLate: 2, dueOn: "2027-01-05"))
        #expect(late.rowLine(.init(countsAs: .call, daysLate: 2)) == "Call, 2 days late")
        #expect(late.rowLine(.init(countsAs: .call, daysLate: 1)) == "Catch up, 2 days late")
        #expect(late.rowLine(.init(countsAs: .call, daysLate: 0)) == "Catch up, 2 days late")
    }

    // Break: a break with no end shown with no words, or a missed promise hidden by the break (specs/003-friends,
    // "Taking a break": one you miss still makes you late).
    @Test func aBreakSaysWhenTheyreBack() {
        let resting = FriendStanding(tag: .onBreak)
        #expect(friend(resting, onBreak: .init(until: "2027-01-11")).rowLine() == "Back Mon, Jan 11")
        #expect(friend(resting, onBreak: .init(until: nil)).rowLine() == "Until you're ready")
        let late = FriendStanding(tag: .onBreak, daysLate: 2)
        #expect(friend(late, onBreak: .init(until: "2027-01-11")).rowLine() == "2 days late")
    }

    // Beside the tag on their page (spec "A friend's page": "Drifting · 1 day late", "Caught up · Due Sat, Jan 9").
    // Break: a late friend shown a day that passed, or the due day left out.
    @Test func thePageSaysHowLateOrWhenDue() {
        #expect(friend(.init(tag: .drifting, daysLate: 1, dueOn: "2026-12-30")).pageLine == "1 day late")
        #expect(friend(.init(tag: .due, dueOn: "2026-12-31")).pageLine == "Today")
        #expect(friend(.init(tag: .caughtUp, dueOn: "2027-01-09")).pageLine == "Due Sat, Jan 9")
        #expect(friend(.init(tag: .caughtUp), rhythm: nil).pageLine == nil)
        #expect(friend(.init(tag: .onBreak), onBreak: .init(until: "2027-01-11")).pageLine == "Back Mon, Jan 11")
        #expect(friend(nil).pageLine == "Rhythm due Jan 5")
    }

    // "End the break" says when it ends anyway. Break: the row saying only "2 days late" while a missed promise waits.
    @Test func endingABreakSaysWhenItEnds() {
        let late = FriendStanding(tag: .onBreak, daysLate: 2)
        #expect(friend(late, onBreak: .init(until: "2027-01-11")).breakLine == "Back Mon, Jan 11")
        #expect(friend(late, onBreak: .init(until: nil)).breakLine == "Until you're ready")
    }

    // Break: "13 of 16" the wrong way round, "0 of 0" shown to a new friend, or an older server's friend not loading.
    @Test func readsOnTimeAndStars() async {
        let friends = [
            Self.json(#""onTime":{"good":13,"of":16},"stars":240,"#),
            Self.json(#""onTime":{"good":0,"of":0},"stars":0,"#),
            Self.json(""),
        ]
        let store = Self.store(friends)
        await store.load()
        #expect(store.all.map(\.onTime) == [.init(good: 13, of: 16), nil, nil])
        #expect(store.all.map(\.stars) == [240, 0, nil])
    }

    // Break: an empty line under a friend with no rhythm, or on a server that doesn't send the tag yet.
    @Test func withNoDayTheServersLineShows() {
        #expect(friend(.init(tag: .caughtUp), rhythm: nil, status: "No rhythm").rowLine() == "No due day")
        #expect(friend(nil).rowLine() == "Rhythm due Jan 5")
    }

    // Break: a tag read as another one, or the list failing to load when the server leaves the tag out.
    @Test func readsTheTagFromTheServer() async {
        let rows = [
            ("caught_up", 0, FriendTag.State.caughtUp), ("due", 0, .due), ("drifting", 2, .drifting),
            ("far_away", 3, .farAway), ("on_break", 0, .onBreak),
        ]
        let friends =
            rows.map { Self.json(#""standing":{"tag":"\#($0.0)","daysLate":\#($0.1),"dueOn":null},"#) }
            + [Self.json("")]
        let store = Self.store(friends)
        await store.load()
        #expect(store.all.map(\.standing) == rows.map { FriendStanding(tag: $0.2, daysLate: $0.1) } + [nil])
    }

    private static func store(_ friends: [String]) -> FriendsStore {
        FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"),
                transport: StubTransport(
                    json: #"{"groups":[{"group":"needs_you","friends":[\#(friends.joined(separator: ","))]}]}"#),
                accessToken: { realToken }))
    }

    private static func json(_ standing: String) -> String {
        #"{"id":"f1","firstName":"Leo","shortName":"Leo","rhythmDays":7,"birthday":null,"pips":2,"lastCaughtUpOn":null,"#
            + #""onBreak":null,\#(standing)"status":"No rhythm","nudgesADay":1,"birthdayNudges":true}"#
    }
}
