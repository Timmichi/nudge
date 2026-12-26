import Foundation
import Testing

@testable import Nudge

/// The friends you picked with @ go with the message (spec 010, "Picking a friend with @"), against a fake server.
/// Nothing calls an AI.
@MainActor struct ChatPicksTests {
    private let defaults = UserDefaults(suiteName: "chat-picks-\(UUID().uuidString)")!

    private func store(_ answers: [FakeServer.Answer]) -> (ChatStore, FakeServer) {
        let server = FakeServer(answers)
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        return (ChatStore(api: api, defaults: defaults, clock: ManualClock()), server)
    }

    private static let talk = FakeServer.Answer.json(
        .ok, #"{"outcome":"answered","line":"Sounds fun.","answer":{"kind":"talk","cards":[]},"looked":[]}"#)

    /// "Dinner with Sam Lee ": the words, then each friend picked with @, by the id in lowercase.
    private static func picking(_ names: String..., after words: String) throws -> MentionedText {
        try names.reduce(into: MentionedText()) { text, name in
            _ = text.type(text.text + (text.text.isEmpty ? words : "and ") + "@")
            let friend = FriendItem(
                id: name.lowercased(), name: name, firstName: name, middleName: nil, lastName: nil, contactId: nil,
                rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
            _ = text.pick(friend, for: try #require(text.asked(at: text.text.utf16.count)), among: [friend])
        }
    }

    private func sent(_ server: FakeServer, _ index: Int) throws -> [String: Any] {
        let data = try #require(server.bodies[index].data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func picks(_ server: FakeServer, _ index: Int) throws -> [String]? {
        try sent(server, index)["friendIds"] as? [String]
    }

    private func marked(_ text: MentionedText) -> [String] {
        text.marks.map { (text.text as NSString).substring(with: $0.range) }
    }

    /// Break: the picks not sent, in another order, or one picked twice sent twice.
    @Test func aMessageSendsItsPicks() async throws {
        let (store, server) = store([Self.talk, Self.talk])
        await store.send(try Self.picking("Priya", "Noah", "Priya", after: "  Dinner with "))
        #expect(try sent(server, 0)["text"] as? String == "Dinner with Priya and Noah and Priya")
        #expect(try picks(server, 0) == ["priya", "noah"])
        await store.send("Dinner with Noah")
        #expect(try sent(server, 1)["friendIds"] == nil)
    }

    /// Break: Retry forgetting who you picked, or sending a friend you've deleted, which the server refuses.
    @Test func retrySendsThemAgain() async throws {
        let (store, server) = store([Self.talk, Self.talk, Self.talk])
        await store.send(try Self.picking("Priya", "Noah", after: "Dinner with "))
        await store.retry()
        #expect(try picks(server, 1) == ["priya", "noah"])
        store.isFriend = { $0 != "priya" }
        await store.retry()
        #expect(try picks(server, 2) == ["noah"])
    }

    /// The app closed in between. Break: Try again without your picks, with one you've deleted since, or the message
    /// watched for help a second time as if it were another.
    @Test func tryAgainSendsThemAgain() async throws {
        let (first, _) = store([.offline])
        await first.send(try Self.picking("Priya", "Noah", after: "Dinner with "))
        let (second, server) = store([Self.talk, Self.talk, Self.talk])
        second.isFriend = { $0 != "priya" }
        await second.checkForHelp()
        #expect(try picks(server, 0) == ["noah"])
        await second.tryAgain()
        #expect(try picks(server, 1) == ["noah"])
        await second.checkForHelp()
        #expect(server.requests.count == 2)
    }

    /// Deleted on another phone, and still on this one's list. Break: the message stuck on Try again, which sends the same
    /// friend again, or its words never read for help.
    @Test func aFriendWhoIsGoneNeverStopsIt() async throws {
        let refused = FakeServer.Answer.json(.badRequest, #"{"error":"bad_request"}"#)
        let (store, server) = store([refused, Self.talk])
        await store.send(try Self.picking("Priya", after: "Dinner with "))
        #expect(try picks(server, 0) == ["priya"])
        #expect(try sent(server, 1)["text"] as? String == "Dinner with Priya")
        #expect(try sent(server, 1)["friendIds"] == nil)
        #expect(!store.canTryAgain)
    }

    /// The mic takes out the spaces around the box's words and adds what it heard. Break: the picks gone with them.
    @Test func talkingKeepsThem() throws {
        let (store, _) = store([])
        store.words = try Self.picking("Priya", after: "\n Dinner with ")
        store.draft = "Dinner with Priya on Friday"
        #expect(store.draft == "Dinner with Priya on Friday")
        #expect(marked(store.words) == ["Priya"])
    }

    /// Break: a name in the box plain text again once the app closes.
    @Test func theBoxKeepsThem() throws {
        let (first, _) = store([])
        first.words = try Self.picking("Priya", after: "Dinner with ")
        first.keep()
        let (second, _) = store([])
        #expect(second.words == first.words)
        #expect(marked(second.words) == ["Priya"])
    }

    /// Break: the words given back as plain text, or a mark on the wrong letters after they join the ones in the box.
    @Test func wordsGivenBackAreMarkedAgain() async throws {
        let held = FakeServer.Held(.json(.ok, #"{"outcome":"daily_limit"}"#))
        let (store, _) = store([.held(held)])
        let asking = Task { await store.send(try Self.picking("Priya", after: "\n Dinner with ")) }
        await held.sent()
        store.words = try Self.picking("Noah", after: "Call ")
        held.release()
        try await asking.value
        #expect(store.draft == "Dinner with Priya\nCall Noah ")
        #expect(marked(store.words) == ["Priya", "Noah"])
        #expect(store.words.friendIds == ["priya", "noah"])
    }

    /// Break: a message sent while Nudge answers losing its picks on the way to the box, or more than the server takes.
    @Test func wordsThatJoinTheBoxKeepTheFirst20() async throws {
        let held = FakeServer.Held(Self.talk)
        let (store, _) = store([.held(held)])
        let asking = Task { await store.send("Hi") }
        await held.sent()
        let many = (1...19).map { "Friend\($0)" }
        store.words = try many.reduce(MentionedText()) { all, name in
            all.followed(by: try Self.picking(name, after: "Call "), atMost: 20)
        }
        await store.send(try Self.picking("Priya", "Noah", "Priya", after: "Dinner with "))
        #expect(store.draft.hasSuffix("\nDinner with Priya and Noah and Priya"))
        #expect(store.words.friendIds == many.map { $0.lowercased() } + ["priya"])
        #expect(marked(store.words).suffix(2) == ["Priya", "Priya"])
        held.release()
        await asking.value
    }
}
