import Foundation
import Testing

@testable import Nudge

/// What the phone shows for the real model's answers (specs/010-nudge-agent/evals.md, "What the phone shows"). Each case
/// in AgentAnswers.json was saved from an eval run (`pnpm --filter @nudge/api evals --keep-answers`, cases that passed
/// the server's checks): its messages go through the chat as typed, the server answering what it answered then, and
/// the chat's own card code places them. Nothing calls an AI.
@MainActor struct AgentAnswerTests {
    struct Message: Sendable {
        let text: String
        /// The server's body, as JSON.
        let answer: String
        /// The refs of the open cards the message went with, in order; the chat gives its own.
        let refs: [String]
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let id: String
        let today: String
        let friends: [String: String]
        /// A follow-up that changes the first message's card.
        let change: Bool
        let messages: [Message]
        var testDescription: String { id }
    }

    nonisolated static let cases: [Case] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("AgentAnswers.json")
        guard let data = try? Data(contentsOf: file),
            let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        return list.compactMap { item in
            guard let id = item["id"] as? String, let today = item["today"] as? String,
                let friends = item["friends"] as? [String: String], let change = item["change"] as? Bool,
                let messages = item["messages"] as? [[String: Any]]
            else { return nil }
            return Case(
                id: id, today: today, friends: friends, change: change,
                messages: messages.compactMap { message in
                    guard let text = message["text"] as? String, let answer = message["answer"],
                        let body = try? JSONSerialization.data(withJSONObject: answer),
                        let refs = message["refs"] as? [String]
                    else { return nil }
                    return Message(text: text, answer: String(decoding: body, as: UTF8.self), refs: refs)
                })
        }
    }()

    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "answers-\(UUID().uuidString)")!

    /// The saved answers are there, with the cases this test was written for. Break: the file missing or unreadable,
    /// which would leave the test below with nothing to check.
    @Test func theSavedAnswersAreThere() {
        let ids = Set(Self.cases.map(\.id))
        for id in ["ideas-one-friend", "walk-alone", "make-it-sunday"] { #expect(ids.contains(id), "no \(id)") }
    }

    /// Each card shows who it's for and how it counts the way the spec says (Tim, 2026-12-18, #590), and a change stays
    /// one card (spec 010, "Change it by talking, in place"). Break: the chat dropping an idea's friends ("Send Jeun a
    /// photo" for Just you), Counts as on a promise to yourself, or a change shown as a second card.
    @Test(arguments: AgentAnswerTests.cases) func thePhoneShowsWhatTheServerMeant(_ saved: Case) async {
        let server = FakeServer([])
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            clock: ManualClock())
        store.today = { saved.today }
        store.name = { saved.friends[$0] ?? "a friend" }
        var before = 0
        for (index, message) in saved.messages.enumerated() {
            let open = store.openCards.suffix(ChatCalls.openCardsSent).map(\.ref)
            var answer = message.answer
            for (theirs, ours) in zip(message.refs, open) {
                answer = answer.replacingOccurrences(of: theirs, with: ours)
            }
            server.then(.json(.ok, answer))
            before = cards(store).count
            await store.send(message.text)
            // A new card is for the friends its words name; a change keeps Nudge's friends ("Sam can't come").
            if index == 0 || !saved.change { forWhoItSays(cards(store), saved) }
        }
        for card in cards(store) where card.kind == .promise && card.friendIds.isEmpty && card.unknownNames.isEmpty {
            #expect(card.shownCountsAs == nil, "\(saved.id): \"\(card.what)\" is for just you but shows a Counts as")
        }
        if saved.change {
            #expect(cards(store).count == before, "\(saved.id): the change shows as another card")
        }
    }

    private func cards(_ store: ChatStore) -> [ProposedCard] {
        store.items.compactMap { if case .card(let card, _) = $0.body { card } else { nil } }
    }

    /// Every friend whose saved name a promise's words write as a word is on it.
    private func forWhoItSays(_ shown: [ProposedCard], _ saved: Case) {
        for card in shown where card.kind == .promise {
            let missing = saved.friends.filter { id, name in
                !card.friendIds.contains(id) && card.what.range(of: Self.word(name), options: .regularExpression) != nil
            }
            #expect(missing.isEmpty, "\(saved.id): \"\(card.what)\" doesn't have \(missing.values.sorted()) on it")
        }
    }

    private static func word(_ name: String) -> String {
        "(?<!\\p{L})\(NSRegularExpression.escapedPattern(for: name))(?!\\p{L})"
    }
}
