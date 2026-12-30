import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Saving the first-time setup's picks after sign-in (specs/019-first-setup, "Rules" and "Checks").
@MainActor struct SetupSavingTests {
    private static func friend(_ id: String, first: String, last: String? = nil, contact: String? = nil) -> String {
        func json(_ text: String?) -> String { text.map { "\"\($0)\"" } ?? "null" }
        return #"{"id":"\#(id)","firstName":"\#(first)","lastName":\#(json(last)),"shortName":"\#(first)","#
            + #""contactId":\#(json(contact)),"rhythmDays":14,"birthday":null,"pips":3,"lastCaughtUpOn":null,"#
            + #""onBreak":null,"status":"Rhythm due Jan 10","nudgesADay":1,"birthdayNudges":true}"#
    }

    private static func list(_ friends: String...) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[\#(friends.joined(separator: ","))]},"#
                + #"{"group":"taking_a_break","friends":[]}]}"#)
    }

    private static let leo = friend("leo", first: "Leo", last: "Park")
    private static let account = FakeServer.Answer.json(.ok, meJSON(id: "me", timeZone: "America/New_York"))
    private static let added = FakeServer.Answer.json(.created, leo)
    private static let noted = FakeServer.Answer.json(
        .created, #"{"lines":[{"id":"line-1","text":"New job","day":"2026-12-27","friendIds":["leo"]}]}"#)
    private static let texted = FakeServer.Answer.json(
        .created,
        #"{"bubble":{"id":"made","kind":"caught_up","nudgeType":null,"text":"Caught up with Leo","details":"","#
            + #""countsAs":"text","stars":10,"day":"2026-12-27","time":null,"state":"done","label":"Caught up","#
            + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[]},"stars":{"kind":10,"keptYourWord":0,"noneBecause":null},"#
            + #""starTotal":110,"changeId":"change-1","rhythmRenewed":[],"stillWant":null,"streak":null}"#)

    private static let picks = SetupPicks(
        friend: .init(firstName: "Leo", lastName: "Park", rhythmDays: 14), news: "New job", did: .text,
        didOn: "2026-12-27")

    private func saving(_ server: FakeServer, _ picks: SetupPicks = Self.picks) -> SetupSaving {
        SetupSaving(
            picks,
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }),
            retryPause: .zero)
    }

    private func calls(_ server: FakeServer) -> [String] {
        server.requests.map { "\($0.method.rawValue) \($0.path ?? "")" }
    }

    // Break: the note or the text sent before the friend exists, or the friend before the account.
    @Test func savesInOrder() async {
        let server = FakeServer([Self.account, Self.list(), Self.added, Self.list(Self.leo), Self.noted, Self.texted])
        let saving = saving(server)
        await saving.save()
        #expect(
            calls(server) == [
                "PUT /v1/me", "GET /v1/friends", "POST /v1/friends", "GET /v1/friends",
                "POST /v1/notes/today/lines/batch",
                "POST /v1/friends/leo/caught-up",
            ])
        guard case .saved(let friend) = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
        #expect(friend.id == "leo")
    }

    // Spec: "Trying again never adds Leo twice". Break: adding again after an add whose answer was lost.
    @Test func anAddWithALostAnswerIsntSentTwice() async {
        let server = FakeServer([Self.account, Self.list(), .offline])
        let saving = saving(server)
        await saving.save()
        #expect(saving.state == .failed([.friend, .news, .did]))
        // The server did add Leo.
        server.answers = [Self.account, Self.list(Self.leo), Self.noted, Self.texted]
        await saving.save()
        #expect(calls(server).filter { $0 == "POST /v1/friends" }.count == 1)
        guard case .saved = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
    }

    // Break: adding without knowing who's on the list, which could be the second Leo.
    @Test func addsNobodyWhenTheListCantBeRead() async {
        let server = FakeServer([Self.account, .offline])
        let saving = saving(server)
        await saving.save()
        #expect(saving.state == .failed([.friend, .news, .did]))
        #expect(!calls(server).contains("POST /v1/friends"))
    }

    // Spec: Try again "carries on from the step that failed". Break: starting over, or a new id for the text, which
    // would pay its stars twice.
    @Test func tryAgainCarriesOnFromTheStepThatFailed() async throws {
        let server = FakeServer([
            Self.account, Self.list(), Self.added, Self.list(Self.leo), Self.noted, .offline, .offline, .offline,
        ])
        let saving = saving(server)
        await saving.save()
        #expect(saving.state == .failed([.did]))
        let before = server.requests.count
        server.answers = [Self.texted]
        await saving.save()
        #expect(Array(calls(server).dropFirst(before)) == ["POST /v1/friends/leo/caught-up"])
        #expect(Set(server.bodies.suffix(4)).count == 1)
    }

    // Break: a text you did send lost because the note beside it can't be saved.
    @Test func aRefusedNoteStillSavesTheText() async {
        let server = FakeServer([
            Self.account, Self.list(Self.leo), .json(.conflict, #"{"error":"in_recently_deleted"}"#), Self.texted,
        ])
        let saving = saving(server)
        await saving.save()
        #expect(calls(server).last == "POST /v1/friends/leo/caught-up")
        #expect(saving.state == .failed([.news]))
        // Break: closing the app now brings the setup back, and the text is saved again.
        #expect(saving.isKept)
    }

    // Break: only the note named when the text you sent isn't saved either.
    @Test func saysEveryPartThatFailed() async {
        let server = FakeServer([
            Self.account, Self.list(), Self.added, Self.list(Self.leo), .offline, .offline, .offline,
            .offline, .offline, .offline,
        ])
        let saving = saving(server)
        await saving.save()
        #expect(saving.state == .failed([.news, .did]))
        #expect(!saving.isKept)
    }

    // Break: "Couldn't save Leo" when Leo was added and only the list couldn't be read after it.
    @Test func readsTheListAgainAfterAdding() async {
        let server = FakeServer([
            Self.account, Self.list(), Self.added, .offline, Self.list(Self.leo), Self.noted, Self.texted,
        ])
        let saving = saving(server)
        await saving.save()
        guard case .saved = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
    }

    // Break: a text sent on Sunday counted on Monday, when it's saved after midnight.
    @Test func whatYouDidKeepsItsDay() async throws {
        let server = FakeServer([Self.account, Self.list(Self.leo), Self.noted, Self.texted])
        await saving(server).save()
        #expect(try #require(server.bodies.last).contains("2026-12-27"))
    }

    // Spec 015: words about suicide or self-harm show the crisis screen. Break: the setup carries on as if nothing was
    // said, or asks to try the note again.
    @Test func crisisWordsShowTheCrisisScreen() async {
        let server = FakeServer([
            Self.account, Self.list(Self.leo), .json(.unprocessableContent, #"{"error":"crisis"}"#), Self.texted,
        ])
        let saving = saving(server)
        await saving.save()
        #expect(saving.crisisShown)
        guard case .saved = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
    }

    // Spec: "that friend is used and their rhythm isn't changed". Break: a second Leo, or a PATCH of the rhythm.
    @Test func usesTheFriendYouHave() async {
        let server = FakeServer([Self.account, Self.list(Self.leo), Self.noted, Self.texted])
        let saving = saving(server)
        await saving.save()
        #expect(
            calls(server) == [
                "PUT /v1/me", "GET /v1/friends", "POST /v1/notes/today/lines/batch", "POST /v1/friends/leo/caught-up",
            ])
    }

    // Break: a friend in Recently deleted added as someone new, or stopping there.
    @Test func bringsBackAFriendFromRecentlyDeleted() async {
        let server = FakeServer([
            Self.account, Self.list(), .json(.conflict, #"{"error":"in_recently_deleted","id":"leo"}"#), Self.list(),
            .json(.ok, Self.leo), Self.list(Self.leo), Self.noted, Self.texted,
        ])
        let saving = saving(server)
        await saving.save()
        #expect(calls(server).contains("POST /v1/friends/leo/restore"))
        guard case .saved = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
    }

    // Spec: "Not now" carries on, and what's new can be skipped. Break: a catch-up or an empty note saved anyway.
    @Test func notNowAndNoNewsSaveOnlyTheFriend() async {
        let server = FakeServer([Self.account, Self.list(), Self.added, Self.list(Self.leo)])
        let saving = saving(server, SetupPicks(friend: Self.picks.friend, news: "  ", did: nil))
        await saving.save()
        #expect(calls(server).last == "GET /v1/friends")
        guard case .saved = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
    }

    // Spec, "What gets saved" and "Saved in order": hopes go with the account and with Leo, and someone you miss comes
    // last. Break: hopes picked in the story never sent, or a second friend saved before what you did for the first.
    @Test func savesHopesAndSomeoneYouMiss() async throws {
        let priya = Self.friend("priya", first: "Priya")
        let server = FakeServer([
            Self.account, Self.list(), Self.added, Self.list(Self.leo), Self.texted,
            Self.list(Self.leo), .json(.created, priya), Self.list(Self.leo, priya),
        ])
        var leo = Self.picks.friend
        leo.hopes = [.closer]
        let saving = saving(
            server,
            SetupPicks(friend: leo, hopes: [.closer, .back], did: .text, missed: .init(firstName: "Priya")))
        await saving.save()
        #expect(
            calls(server) == [
                "PUT /v1/me", "GET /v1/friends", "POST /v1/friends", "GET /v1/friends",
                "POST /v1/friends/leo/caught-up", "GET /v1/friends", "POST /v1/friends", "GET /v1/friends",
            ])
        #expect(try Self.hopes(in: server.bodies[0]) == ["closer", "back"])
        #expect(try Self.hopes(in: #require(server.bodies.first { $0.contains("\"Leo\"") })) == ["closer"])
        #expect(saving.missed?.id == "priya")
        guard case .saved = saving.state else {
            Issue.record("not saved: \(saving.state)")
            return
        }
    }

    // Break: a setup that didn't ask what you're hoping for sends an empty list, which clears the ones you have.
    @Test func hopesNeverAskedAreLeftAlone() async throws {
        let server = FakeServer([Self.account, Self.list(Self.leo)])
        await saving(server, SetupPicks(friend: Self.picks.friend)).save()
        #expect(try Self.hopes(in: #require(server.bodies.first)) == nil)
    }

    // Break: someone you miss who couldn't be added is lost without a word.
    @Test func saysWhenSomeoneYouMissIsntSaved() async {
        let server = FakeServer([Self.account, Self.list(Self.leo), .offline])
        let saving = saving(server, SetupPicks(friend: Self.picks.friend, missed: .init(firstName: "Priya")))
        await saving.save()
        #expect(saving.state == .failed([.missed]))
        // Closing the app now mustn't bring the setup back: it would save your text to Leo a second time.
        #expect(saving.isKept)
    }

    private static func hopes(in body: String) throws -> [String]? {
        try (JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["hopes"] as? [String]
    }

    // The server's rule for the same person. Break: two people called Leo Park, each with their own contact, made one.
    @Test func twoContactsWithTheSameNameAreTwoPeople() async throws {
        let server = FakeServer([Self.list(Self.friend("leo", first: "leo", last: "Park", contact: "c1"))])
        let friends = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }))
        await friends.load()
        func found(_ contact: String?, last: String = "Park") -> String? {
            SetupSaving.match(.init(firstName: "Leo", lastName: last, contactId: contact), in: friends.all)?.id
        }
        #expect(found("c2") == nil)
        #expect(found("c1", last: "P") == "leo")
        #expect(found(nil) == "leo")
        #expect(found(nil, last: "") == nil)
    }

    // Break: the note and the text put on whichever Sam Kim comes first.
    @Test func neitherOfTwoWithTheSameName() async {
        let server = FakeServer([
            Self.list(
                Self.friend("a", first: "Sam", last: "Kim", contact: "c1"),
                Self.friend("b", first: "Sam", last: "Kim", contact: "c2"))
        ])
        let friends = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }))
        await friends.load()
        #expect(SetupSaving.match(.init(firstName: "Sam", lastName: "Kim"), in: friends.all) == nil)
        #expect(
            SetupSaving.match(.init(firstName: "Sam", lastName: "Kim", contactId: "c2"), in: friends.all)?.id == "b")
    }
}
