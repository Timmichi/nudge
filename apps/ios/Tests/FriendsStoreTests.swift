import Foundation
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

    private static let friend =
        #"{"id":"f1","name":"Noah","rhythmDays":14,"birthday":null,"pips":3,"#
        + #""lastCaughtUpOn":null,"onBreak":null,"status":"Rhythm due Dec 20"}"#

    // Break: sorting or regrouping on the phone would show a different order from the server's "Who needs you" rules
    // (question G: the server orders the list), or lose the folded break group.
    @Test func keepsTheServersGroupsAndOrder() async {
        let resting =
            #"{"id":"f2","name":"Ava","rhythmDays":7,"birthday":null,"pips":2,"lastCaughtUpOn":null,"#
            + #""onBreak":{"since":"2026-12-01","until":null},"status":"Taking a break"}"#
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
        #expect(await store(transport).add(name: "Noah", rhythmDays: nil, birthday: nil))
        #expect(transport.requests.first?.method == .post)
        #expect(try sent(transport) == ["name": "Noah"])
    }

    @Test func addingSendsTheRhythmAndBirthday() async throws {
        let transport = StubTransport(status: .created, json: Self.friend)
        let birthday = FriendItem.Birthday(month: 3, day: 14, year: nil)
        #expect(await store(transport).add(name: "Noah", rhythmDays: 14, birthday: birthday))
        #expect(try sent(transport) == ["name": "Noah", "rhythmDays": 14, "birthday": ["month": 3, "day": 14]])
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

    // Break: a break with no end sending anything but an empty body would be refused or given an end.
    @Test func aBreakUntilYoureReadyHasNoEnd() async throws {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).takeBreak("f1", until: nil))
        #expect(transport.requests.first?.method == .put)
        #expect(transport.requests.first?.path == "/v1/friends/f1/break")
        #expect(try sent(transport) == [:])
    }

    @Test func endingABreakDeletesIt() async {
        let transport = StubTransport(json: Self.friend)
        #expect(await store(transport).endBreak("f1"))
        #expect(transport.requests.first?.method == .delete)
        #expect(transport.requests.first?.path == "/v1/friends/f1/break")
    }

    // Break: treating a 404 as deleted would hide a friend the server still has.
    @Test func deletingIsDoneOnlyOn204() async {
        #expect(await store(StubTransport(status: .noContent, json: "")).delete("f1"))
        #expect(await !store(StubTransport(status: .notFound, json: #"{"error":"not_found"}"#)).delete("f1"))
    }
}
