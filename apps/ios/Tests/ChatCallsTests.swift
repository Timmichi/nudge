import Foundation
import HTTPTypes
import Testing

@testable import Nudge

/// The chat's calls against a fake server (specs/010-nudge-agent, plan "Proposed routes"). Nothing calls an AI.
struct ChatCallsTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func api(_ transport: StubTransport) -> Client {
        APIClient.make(config: config, transport: transport, accessToken: { realToken })
    }

    /// The route takes at most 20 turns (talk first; was 10), each at most 2,000 characters: the newest 20 go, each cut
    /// to fit, so a long chat still gets an answer. Break: sending all 22 or a 2,100-character turn, which the server
    /// refuses (400), or still only 10, so Nudge forgets what you said a few messages back.
    @Test func sendsTheNewestTwentyTurnsEachCutToFit() async throws {
        let transport = StubTransport(json: #"{"outcome":"off_topic"}"#)
        let turns = (1...22).map { ChatCalls.Turn(from: .you, text: "\($0) " + String(repeating: "a", count: 2_100)) }
        let answer = await ChatCalls.tell(
            api(transport), actionId: UUID().uuidString, text: "make it Sunday", spoken: false, turns: turns)
        #expect(answer.offTopic)
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let texts = try #require((sent["turns"] as? [[String: String]])?.compactMap { $0["text"] })
        #expect(texts.count == 20)
        #expect(texts.first?.hasPrefix("3 ") == true)
        #expect(texts.allSatisfy { $0.count == 2_000 })
    }

    /// The server counts a turn in UTF-16 units, so 1,500 emoji (3,000 units) are cut to 1,000. Break: counting
    /// characters, so every later message is refused (400) once one answered message had many emoji.
    @Test func cutsTurnsAsTheServerCounts() async throws {
        let transport = StubTransport(json: #"{"outcome":"off_topic"}"#)
        let turn = ChatCalls.Turn(from: .you, text: String(repeating: "😀", count: 1_500))
        _ = await ChatCalls.tell(api(transport), actionId: UUID().uuidString, text: "hi", spoken: false, turns: [turn])
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect((sent["turns"] as? [[String: String]])?.first?["text"]?.utf16.count == 2_000)
    }

    /// 5 messages a minute (spec 010, decision 9): the server's 429 has words of its own, and isn't retried. Break:
    /// "Couldn't reach Nudge" for a limit Try again can't get past.
    @Test func tooManyIsItsOwnAnswer() async {
        let transport = StubTransport(status: .tooManyRequests, json: #"{"error":"too_many"}"#)
        let answer = await ChatCalls.tell(
            api(transport), actionId: UUID().uuidString, text: "Dinner with Noah", spoken: false, turns: [])
        guard case .refused("too_many") = answer else {
            Issue.record("got \(answer)")
            return
        }
    }

    /// POST /v1/reminders answers 409 when Remind me instead's nudge can't be Skipped (specs/012-reminders), and the
    /// code comes back as it is. Break: the app no longer builds against the client, or the code is lost.
    @Test func aRefusedReminderSaysWhy() async {
        let transport = StubTransport(status: .conflict, json: #"{"error":"not_skippable"}"#)
        let card = ProposedCard(
            kind: .reminder, what: "Ask about the new job", details: "", day: "2026-12-17", time: nil,
            countsAs: "meet_up", friendIds: [], unknownNames: [], pings: [], needed: [])
        let answer = await ChatCalls.makeReminder(api(transport), actionId: UUID().uuidString, card)
        guard case .refused("not_skippable") = answer else {
            Issue.record("got \(answer)")
            return
        }
    }

    /// A reminder card's day is when its thing happens, and a note card's words are its line (the API's card shape).
    /// Break: a reminder shown with no day, or a note card with no words.
    @Test func readsEachKindOfCard() async throws {
        let transport = StubTransport(
            json: """
                {"outcome":"answered","line":"Two things.","answer":{"kind":"cards","cards":[
                {"kind":"reminder","what":"Cheer Sam on","happensOn":"2026-12-06","friendIds":["s1"],"unknownNames":[],
                "pings":[{"day":"2026-12-05","time":"18:00"}]},
                {"kind":"note","line":"His 10K is on Dec 6","friendIds":["s1"],"unknownNames":[]}]}}
                """)
        let answer = await ChatCalls.tell(
            api(transport), actionId: UUID().uuidString, text: "Sam's 10K", spoken: false, turns: [])
        guard case .saved(let told) = answer, case .cards(let line, let cards, _) = told.answer else {
            Issue.record("got \(answer)")
            return
        }
        #expect(line == "Two things.")
        #expect(cards.map(\.kind) == [.reminder, .note])
        #expect(cards.first?.day == "2026-12-06")
        #expect(cards.last?.what == "His 10K is on Dec 6")
    }

    /// What Nudge looked at comes with the answer, as the server wrote it; an older server sends none. Break: the lines
    /// dropped, or the day line's details lost.
    @Test func lookedComesWithTheAnswer() async throws {
        let transport = StubTransport(
            json: """
                {"outcome":"answered","line":"Sounds good.","answer":{"kind":"talk","cards":[]},
                "looked":[{"text":"Looked at your notes about Noah","details":[],"friendId":"n1"},
                {"text":"Checked your Saturday","details":["Sat, Dec 26: nothing else planned"],"friendId":null}]}
                """)
        let answer = await ChatCalls.tell(
            api(transport), actionId: UUID().uuidString, text: "Noah Saturday", spoken: false, turns: [])
        guard case .saved(let told) = answer else {
            Issue.record("got \(answer)")
            return
        }
        #expect(
            told.looked == [
                .init(text: "Looked at your notes about Noah", details: [], friendId: "n1"),
                .init(text: "Checked your Saturday", details: ["Sat, Dec 26: nothing else planned"], friendId: nil),
            ])
    }

    /// Tim, 2026-12-18: "Send Jeun a photo" showed "Just you" with "Counts as Text", and a walk alone counted as a meet
    /// up. An idea's card is for the friends the server says (an older server sends none), and one for nobody asks who
    /// it's for (Tim, 2026-12-22). Break: an idea's friend lost, or a card for nobody that doesn't ask.
    @Test func ideasKeepTheirFriendsAndOneForNobodyAsks() async throws {
        let transport = StubTransport(
            json: """
                {"outcome":"answered","line":"3 ideas for you","answer":{"kind":"ideas","ideas":[
                {"text":"Send Jeun a photo","details":"","countsAs":"text","friendIds":["j1"]},
                {"text":"Go for a walk","details":"","countsAs":"meet_up","friendIds":[]},
                {"text":"Cook dinner","details":"","countsAs":"meet_up"}]}}
                """)
        let answer = await ChatCalls.tell(
            api(transport), actionId: UUID().uuidString, text: "What can I do", spoken: false, turns: [])
        guard case .saved(let told) = answer, case .ideas(_, let cards) = told.answer else {
            Issue.record("got \(answer)")
            return
        }
        #expect(cards.map(\.friendIds) == [["j1"], [], []])
        #expect(cards.map(\.needsFriend) == [false, true, true])
    }
}

extension Saving.Answer where Value == ChatCalls.Told {
    fileprivate var offTopic: Bool { if case .saved(let told) = self, told.answer == .offTopic { true } else { false } }
}
