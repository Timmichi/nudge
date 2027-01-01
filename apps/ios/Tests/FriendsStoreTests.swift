import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// specs/003-friends, "The API": what the app sends for each change, and the list kept in the server's order.
@MainActor struct FriendsStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ transport: StubTransport) -> FriendsStore {
        FriendsStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    /// The body of the one request sent, as JSON.
    private func sent(_ transport: StubTransport) throws -> [String: AnyHashable] {
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: AnyHashable])
    }

    nonisolated private static let friend =
        #"{"id":"f1","firstName":"Noah","shortName":"Noah","rhythmDays":14,"birthday":null,"pips":3,"#
        + #""lastCaughtUpOn":null,"onBreak":null,"status":"Rhythm due Dec 20","nudgesADay":1,"birthdayNudges":true}"#

    // Break: sorting or regrouping on the phone would show a different order from the server's "Who needs you" rules
    // (question G: the server orders the list), or lose the folded break group.
    @Test func keepsTheServersGroupsAndOrder() async {
        let resting =
            #"{"id":"f2","firstName":"Ava","shortName":"Ava","rhythmDays":7,"birthday":null,"pips":2,"#
            + #""lastCaughtUpOn":null,"onBreak":{"since":"2026-12-01","until":null},"status":"Taking a break","nudgesADay":1,"birthdayNudges":true}"#
        let json =
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
            + #"{"group":"everyone_else","friends":[\#(Self.friend)]},{"group":"taking_a_break","friends":[\#(resting)]}]}"#
        let friends = store(StubTransport(json: json))
        await friends.load()

        guard case .loaded(let groups) = friends.state else {
            Issue.record("expected the list, got \(friends.state)")
            return
        }
        #expect(groups.map(\.kind) == [.needsYou, .thisWeek, .everyoneElse, .takingABreak])
        #expect(groups[2].friends.map(\.status) == ["Rhythm due Dec 20"])
        #expect(groups[3].friends.first?.onBreak == FriendItem.Break(until: nil))
    }

    // What repeats with a friend, for their page (specs/016-repeats, rule 9). Break: asking without the friend, or a
    // failed read looking like a friend with none (FriendPageTests has the page).
    @Test func readsWhatRepeatsWithAFriend() async {
        let gym =
            #"{"id":"r1","friendIds":["f1"],"text":"Gym","details":"","countsAs":"meet_up","place":null,"time":"18:00","#
            + #""repeat":{"every":"week","interval":1,"weekdays":[2],"startsOn":"2026-12-22"},"#
            + #""words":"Every Tue","next":"2026-12-29","remind":{"on":true,"pings":null},"endedAt":null,"recent":null}"#
        let transport = ScriptedTransport([(.ok, #"{"regulars":[\#(gym)]}"#), (.internalServerError, "")])
        let friends = FriendsStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
        #expect(await friends.repeats(with: "f1")?.map(\.text) == ["Gym"])
        #expect(transport.requests.first?.path == "/v1/regulars?friendId=f1")
        #expect(await friends.repeats(with: "f1") == nil)
    }

    // Break: the ghost's initials taken from the first two words of the whole name, so Mary Jane Shah shows MJ, not MS
    // (specs/003-friends, "Initials": the first letters of the first and last names).
    @Test func initialsComeFromTheFirstAndLastName() async {
        let mary =
            #"{"id":"f3","firstName":"Mary Jane","lastName":"Shah","shortName":"Mary Jane","rhythmDays":7,"#
            + #""birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"status":"Rhythm due Dec 20","nudgesADay":1,"birthdayNudges":true}"#
        let json =
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
            + #"{"group":"everyone_else","friends":[\#(mary)]},{"group":"taking_a_break","friends":[]}]}"#
        let friends = store(StubTransport(json: json))
        await friends.load()
        guard case .loaded(let groups) = friends.state, let friend = groups[2].friends.first else {
            Issue.record("expected Mary Jane, got \(friends.state)")
            return
        }
        // The ghost takes the first letter of each of these two words.
        #expect(friend.initialsName == "Mary Shah")
    }

    // Break: a list that can't be read showing an empty list would look like all your friends were gone.
    @Test func saysSoWhenTheListCantBeRead() async {
        let friends = store(StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#))
        await friends.load()
        #expect(friends.state == .failed)
    }

    // Break: sending null for no rhythm is a 400 (a null is never sent; left out means none), and sending the
    // closeness answer would store what the founder decided not to keep.
    @Test func addingWithNoRhythmLeavesItOut() async throws {
        let transport = StubTransport(status: .created, json: Self.friend)
        #expect(await store(transport).add(.init(firstName: "Noah")) == .added(id: "f1"))
        #expect(transport.requests.first?.method == .post)
        #expect(try sent(transport) == ["firstName": "Noah"])
    }

    // A friend's first rhythm turns on the evening-before and due-day notifications, so iOS asks to allow them
    // (specs/012-reminders, decision 7; Tim, 2026-12-28). Break: a friend added with a rhythm that never asks, or one
    // added with none, or not added at all, that does.
    @Test(
        arguments: [
            (14, .created, friend, true), (nil, .created, friendWithNoRhythm, false),
            (14, .conflict, #"{"error":"in_recently_deleted","id":"f9"}"#, false),
        ] as [(Int?, HTTPResponse.Status, String, Bool)])
    func addingAFriendWithARhythmAsksForNotifications(
        rhythm: Int?, status: HTTPResponse.Status, answer: String, asks: Bool
    ) async {
        let friends = store(StubTransport(status: status, json: answer))
        var asked = false
        friends.askToNotify = { asked = true }
        _ = await friends.add(.init(firstName: "Noah", rhythmDays: rhythm))
        #expect(asked == asks)
    }

    // The same for a friend who gets a rhythm later, on their page. Break: only new friends asking, or None or a
    // failed save asking.
    @Test(
        arguments: [
            (14, .ok, true), (nil, .ok, false), (14, .internalServerError, false),
        ] as [(Int?, HTTPResponse.Status, Bool)])
    func givingAFriendARhythmAsksForNotifications(rhythm: Int?, status: HTTPResponse.Status, asks: Bool) async {
        let friends = store(StubTransport(status: status, json: Self.friend))
        var asked = false
        friends.askToNotify = { asked = true }
        _ = await friends.change("f1", .init(rhythmDays: .some(rhythm)))
        #expect(asked == asks)
    }

    // The same for Bring back, which returns them with the rhythm they had. Break: Bring back never asking, or asking
    // for a friend who has no rhythm.
    @Test(arguments: [(friend, true), (friendWithNoRhythm, false)])
    func bringingBackAFriendWithARhythmAsksForNotifications(answer: String, asks: Bool) async {
        let friends = store(StubTransport(json: answer))
        var asked = false
        friends.askToNotify = { asked = true }
        _ = await friends.restore("f1")
        #expect(asked == asks)
    }

    nonisolated private static let friendWithNoRhythm = friend.replacingOccurrences(
        of: #""rhythmDays":14"#, with: #""rhythmDays":null"#)

    // Break: treating 409 in_recently_deleted as a failure ("Couldn't add") or always sending startFresh, so the
    // sheet never asks "Bring back your history with Sam?" and their history stays in Recently deleted
    // (specs/005-promises, "F2 follow-up").
    @Test func aMatchInRecentlyDeletedIsAskedAbout() async throws {
        let transport = StubTransport(status: .conflict, json: #"{"error":"in_recently_deleted","id":"f9"}"#)
        #expect(await store(transport).add(.init(firstName: "Sam")) == .inRecentlyDeleted(id: "f9"))
        #expect(try sent(transport) == ["firstName": "Sam"])
    }

    // Break: Bring back dropping the contact just picked, so a friend once typed in by hand comes back with no photo
    // (review of #177).
    @Test func bringingBackLinksThePickedContact() async throws {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).restore("f1", contactId: "C9"))
        #expect(
            transport.requests.filter { $0.method != .get }.map(\.path) == ["/v1/friends/f1/restore", "/v1/friends/f1"])
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: String] == ["contactId": "C9"])
    }

    // Break: "Start fresh" not saying so, which the server answers with the same 409, so it could never be chosen.
    @Test func startingFreshSaysSo() async throws {
        let transport = StubTransport(status: .created, json: Self.friend)
        #expect(await store(transport).add(.init(firstName: "Sam"), startFresh: true) == .added(id: "f1"))
        #expect(try sent(transport) == ["firstName": "Sam", "startFresh": true])
    }

    @Test func addingSendsTheRhythmAndBirthday() async throws {
        let transport = StubTransport(status: .created, json: Self.friend)
        let birthday = FriendItem.Birthday(month: 3, day: 14, year: nil)
        #expect(
            await store(transport).add(.init(firstName: "Noah", rhythmDays: 14, birthday: birthday)) == .added(id: "f1")
        )
        #expect(try sent(transport) == ["firstName": "Noah", "rhythmDays": 14, "birthday": ["month": 3, "day": 14]])
    }

    // Break: sending an empty middle name is a 400 (a name part is 1 to 60 characters), and dropping the contact link
    // loses the photo (specs/003-friends, "Names and contact photo").
    @Test func addingFromContactsSendsTheNamePartsAndTheLink() async throws {
        let transport = StubTransport(status: .created, json: Self.friend)
        let friend = FriendsStore.NewFriend(firstName: "Priya", middleName: " ", lastName: " Shah ", contactId: "C1")
        #expect(await store(transport).add(friend) == .added(id: "f1"))
        #expect(try sent(transport) == ["firstName": "Priya", "lastName": "Shah", "contactId": "C1"])
    }

    // Break: sending an empty last name or a null link would be refused, since requests never send null; they're
    // cleared with remove (specs/003-friends, "The API"). A last name of only spaces is empty too.
    @Test func clearingTheLastNameAndTheLinkSaysSo() async throws {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).change("f1", .init(lastName: " ", contactId: .some(nil))))
        #expect(try sent(transport) == ["remove": ["lastName", "contactId"]])
    }

    // Break: leaving rhythm out for None would change nothing, so a friend could never go back to No rhythm.
    @Test func changingToNoRhythmSendsAnEmptyRhythm() async throws {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).change("f1", .init(rhythmDays: .some(nil))))
        #expect(transport.requests.first?.method == .patch)
        #expect(transport.requests.first?.path == "/v1/friends/f1")
        #expect(try sent(transport) == ["rhythm": [String: Int]()])
    }

    // Break: leaving the birthday out to remove it would change nothing.
    @Test func removingTheBirthdaySaysSo() async throws {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).change("f1", .init(birthday: .some(nil))))
        #expect(try sent(transport) == ["removeBirthday": true])
    }

    // Break: a choice sent as another one or not at all, or as its words ("He/him"), which the server refuses
    // (specs/003-friends, "Pronouns": she, he or they).
    @Test(arguments: [(FriendItem.Pronouns.she, "she"), (.he, "he"), (.they, "they")])
    func addingSendsThePickedPronouns(picked: FriendItem.Pronouns, value: String) async throws {
        let transport = StubTransport(status: .created, json: Self.friend)
        #expect(await store(transport).add(.init(firstName: "Noah", pronouns: picked)) == .added(id: "f1"))
        #expect(try sent(transport) == ["firstName": "Noah", "pronouns": value])
    }

    // Break: a saved pick not read back, so Edit opens with nothing picked and Save can't clear it.
    @Test(arguments: [(#""she""#, FriendItem.Pronouns.she), (#""he""#, .he), (#""they""#, .they), ("null", nil)])
    func theListReadsTheirPronouns(json: String, expected: FriendItem.Pronouns?) async {
        let friend = Self.friend.dropLast() + #","pronouns":\#(json)}"#
        let transport = StubTransport(json: #"{"groups":[{"group":"everyone_else","friends":[\#(friend)]}]}"#)
        let store = store(transport)
        await store.load()
        #expect(store.all.map(\.pronouns) == [expected])
    }

    // Break: the second tap on the picked choice doing nothing, so a pick could never be cleared.
    @Test func tappingThePickedPronounsAgainClearsThem() {
        #expect(PronounsField.tapping(.he, picked: nil) == .he)
        #expect(PronounsField.tapping(.they, picked: .he) == .they)
        #expect(PronounsField.tapping(.he, picked: .he) == nil)
    }

    /// Noah Lee, he/him, as Edit friend opens with him.
    private static let noah = FriendItem(
        id: "f1", name: "Noah", firstName: "Noah", middleName: nil, lastName: "Lee", contactId: "C1", rhythmDays: 14,
        birthday: .init(month: 3, day: 14, year: nil), pronouns: .he, pips: 3, onBreak: nil, status: "")

    /// What Save on Edit friend would send for Noah with only these different.
    private func edited(lastName: String = "Lee", pronouns: FriendItem.Pronouns?) -> FriendsStore.Change? {
        .editing(
            Self.noah, firstName: "Noah", middleName: "", lastName: lastName, contactId: "C1",
            birthday: Self.noah.birthday, pronouns: pronouns)
    }

    // Break: Save sending the whole form, or a pick on its own counted as no change and lost; clearing sent as a null or
    // left out, which changes nothing (specs/003-friends, "Pronouns": remove clears them).
    @Test func editingSendsOnlyThePronounsThatChanged() async throws {
        let picked = StubTransport(json: Self.friend)
        #expect(await store(picked).change("f1", try #require(edited(pronouns: .they))))
        #expect(try sent(picked) == ["pronouns": "they"])

        let cleared = StubTransport(json: Self.friend)
        #expect(await store(cleared).change("f1", try #require(edited(pronouns: nil))))
        #expect(try sent(cleared) == ["remove": ["pronouns"]])

        let renamed = StubTransport(json: Self.friend)
        #expect(await store(renamed).change("f1", try #require(edited(lastName: "Kim", pronouns: .he))))
        #expect(try sent(renamed) == ["lastName": "Kim"])
    }

    // Break: Save with nothing changed still calling the server (tasks.md, P2).
    @Test func editingNothingSendsNothing() {
        #expect(edited(pronouns: .he) == nil)
        #expect(edited(lastName: " Lee ", pronouns: .he) == nil)
    }

    // specs/019-first-setup, screen 7: "You can change Leo's on Leo's page."
    // Break: hopes not sent, unpicking them all sending nothing (which keeps the old ones), or the saved ones not read.
    @Test func hopesAreSentClearedAndReadBack() async throws {
        let picked = StubTransport(json: Self.friend)
        #expect(await store(picked).change("f1", .init(hopes: [.closer, .gentle])))
        #expect(try sent(picked) == ["hopes": ["closer", "gentle"]])

        let cleared = StubTransport(json: Self.friend)
        #expect(await store(cleared).change("f1", .init(hopes: [])))
        #expect(try sent(cleared) == ["hopes": [String]()])

        let saved = Self.friend.replacingOccurrences(of: #""pips":"#, with: #""hopes":["back"],"pips":"#)
        let list = StubTransport(
            json: #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[\#(saved)]},{"group":"taking_a_break","friends":[]}]}"#)
        let friends = store(list)
        await friends.load()
        #expect(friends.all.first?.hopes == [.back])
    }

    // Break: a break with no end sending anything but an empty body would be refused or given an end.
    @Test func aBreakUntilYoureReadyHasNoEnd() async throws {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).takeBreak("f1", until: nil))
        #expect(transport.requests.first?.method == .put)
        #expect(transport.requests.first?.path == "/v1/friends/f1/break")
        #expect(try sent(transport) == [:])
    }

    // Break: counting from the phone's date ends a 2-week break on Nudge's own today, and the server refuses it, once
    // "Next day" on staging has moved Nudge 14 days ahead.
    @Test func aBreakCountsFromNudgesTodayNotThePhones() throws {
        let phone = try Date("2026-12-28T20:00:00Z", strategy: .iso8601)
        #expect(BreakSheet.until(14, today: "2027-01-11", now: phone) == "2027-01-25")
        #expect(BreakSheet.until(30, today: "2027-01-11", now: phone) == "2027-02-10")
        #expect(BreakSheet.until(nil, today: "2027-01-11", now: phone) == nil)
    }

    @Test func endingABreakDeletesIt() async {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).endBreak("f1"))
        #expect(transport.requests.first?.method == .delete)
        #expect(transport.requests.first?.path == "/v1/friends/f1/break")
    }

    // Break: not reading the list again after a change leaves a removed friend on screen (from CodeRabbit).
    @Test func readsTheListAgainAfterAChange() async {
        let list = { (friends: String) in
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[\#(friends)]},{"group":"taking_a_break","friends":[]}]}"#
        }
        let server = ScriptedTransport([(.ok, list(Self.friend)), (.noContent, ""), (.ok, list(""))])
        let friends = FriendsStore(api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
        await friends.load()
        #expect(friends.all.map(\.name) == ["Noah"])

        #expect(await friends.delete("f1"))
        #expect(friends.all.isEmpty)
    }

    // Break: a read started before midnight finishing after a newer one puts yesterday's list back (from CodeRabbit).
    @Test func aLateOlderReadDoesntReplaceANewerList() async {
        let list = { (name: String) in
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[\#(Self.friend.replacingOccurrences(of: "Noah", with: name))]},"#
                + #"{"group":"taking_a_break","friends":[]}]}"#
        }
        let server = HeldFirstTransport(first: list("Yesterday"), rest: list("Today"))
        let friends = FriendsStore(api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
        let older = Task { await friends.load() }
        while await !server.firstArrived { await Task.yield() }
        await friends.load()
        await server.releaseFirst()
        await older.value

        #expect(friends.all.map(\.name) == ["Today"])
    }

    // Break: treating a 404 as deleted would hide a friend the server still has.
    @Test func deletingIsDoneOnlyOn204() async {
        #expect(await store(StubTransport(status: .noContent, json: "")).delete("f1"))
        #expect(await !store(StubTransport(status: .notFound, json: #"{"error":"not_found"}"#)).delete("f1"))
    }
}

/// Answers each request with the next of a list of answers, in order. No network.
final class ScriptedTransport: ClientTransport, @unchecked Sendable {
    private var answers: [(HTTPResponse.Status, String)]
    private(set) var requests: [HTTPRequest] = []
    /// The body of each request, as text.
    private(set) var bodies: [String] = []

    init(_ answers: [(HTTPResponse.Status, String)]) { self.answers = answers }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        requests.append(request)
        if let body { bodies.append(try await String(collecting: body, upTo: 100_000)) }
        let (status, json) = answers.isEmpty ? (.internalServerError, "") : answers.removeFirst()
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

/// Holds the first request's answer until released; answers every later one at once. No network.
actor HeldFirstTransport: ClientTransport {
    private let first: String
    private let rest: String
    private(set) var firstArrived = false
    private var release: CheckedContinuation<Void, Never>?
    private var released = false

    init(first: String, rest: String) {
        self.first = first
        self.rest = rest
    }

    func releaseFirst() {
        released = true
        release?.resume()
        release = nil
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var json = rest
        if !firstArrived {
            firstArrived = true
            json = first
            if !released { await withCheckedContinuation { release = $0 } }
        }
        var response = HTTPResponse(status: .ok)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}
