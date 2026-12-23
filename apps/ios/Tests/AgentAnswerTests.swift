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
        /// Nudge's line, when it answered with cards or ideas.
        let line: String?
        /// The promises and ideas the server sent for nobody: no friends, no names to ask about.
        let forNobody: [String]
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

    /// The saved cases, and the place of any the test couldn't read.
    nonisolated static let file: (cases: [Case], unread: [String]) = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("AgentAnswers.json")
        guard let data = try? Data(contentsOf: url),
            let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return ([], ["the file"]) }
        var cases: [Case] = []
        var unread: [String] = []
        for (index, item) in list.enumerated() {
            if let read = read(item) {
                cases.append(read)
            } else {
                unread.append((item["id"] as? String) ?? "#\(index)")
            }
        }
        return (cases, unread)
    }()

    nonisolated static let cases = file.cases

    private nonisolated static func read(_ item: [String: Any]) -> Case? {
        guard let id = item["id"] as? String, let today = item["today"] as? String,
            let friends = item["friends"] as? [String: String], let change = item["change"] as? Bool,
            let list = item["messages"] as? [[String: Any]], !list.isEmpty
        else { return nil }
        var messages: [Message] = []
        for message in list {
            guard let text = message["text"] as? String, let answer = message["answer"] as? [String: Any],
                let body = try? JSONSerialization.data(withJSONObject: answer),
                let refs = message["refs"] as? [String]
            else { return nil }
            let shown = answer["answer"] as? [String: Any]
            let kind = shown?["kind"] as? String
            let promises = (shown?["cards"] as? [[String: Any]] ?? []).filter { $0["kind"] as? String == "promise" }
            let made = promises + (shown?["ideas"] as? [[String: Any]] ?? [])
            let forNobody = made.compactMap { card -> String? in
                let nobody =
                    (card["friendIds"] as? [String] ?? []).isEmpty && (card["unknownNames"] as? [String] ?? []).isEmpty
                return nobody ? (card["what"] ?? card["text"]) as? String : nil
            }
            messages.append(
                Message(
                    text: text, answer: String(decoding: body, as: UTF8.self), refs: refs,
                    line: kind == "cards" || kind == "ideas" ? answer["line"] as? String : nil, forNobody: forNobody))
        }
        return Case(id: id, today: today, friends: friends, change: change, messages: messages)
    }

    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "answers-\(UUID().uuidString)")!

    /// The saved answers are there and every case reads, with the ones this test was written for. Break: the file
    /// missing, or a case the test can't read, which the test below would skip.
    @Test func theSavedAnswersAreThere() {
        #expect(Self.file.unread.isEmpty, "can't read \(Self.file.unread)")
        let ids = Set(Self.cases.map(\.id))
        for id in ["ideas-one-friend", "walk-alone", "make-it-sunday"] { #expect(ids.contains(id), "no \(id)") }
    }

    /// Each card shows who it's for and how it counts the way the spec says (Tim, 2026-12-18, #590), and a change stays
    /// one card (spec 010, "Change it by talking, in place"). Break: the chat dropping an idea's friends ("Send Jeun a
    /// photo" for Just you), a promise for nobody that doesn't ask who it's for, or a change shown as a second card.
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
            // The chat read the answer: Nudge's line is there with its cards, or ideas under their heading (not
            // "Couldn't reach Nudge").
            if let line = message.line {
                #expect(answered(store, line) && !shown(store).isEmpty, "\(saved.id): the chat didn't show the answer")
            }
            // A new card or idea is for the friends its words name; a change keeps Nudge's friends ("Sam can't come").
            if index == 0 || !saved.change { forWhoItSays(shown(store), saved) }
        }
        // What the server sent for nobody asks who it's for: a promise needs a friend.
        let forNobody = Set(saved.messages.last?.forNobody ?? [])
        for card in shown(store) where card.kind == .promise && forNobody.contains(card.what) {
            #expect(card.needsFriend, "\(saved.id): \"\(card.what)\" is for nobody but doesn't ask who it's for")
        }
        if saved.change {
            #expect(cards(store).count == before, "\(saved.id): the change shows as another card")
        }
    }

    private func answered(_ store: ChatStore, _ line: String) -> Bool {
        store.items.contains {
            switch $0.body {
            case .nudge(let shown, true, _): shown == line
            case .ideas(let heading, _, _, _): heading == line
            default: false
            }
        }
    }

    private func cards(_ store: ChatStore) -> [ProposedCard] {
        store.items.compactMap { if case .card(let card, _) = $0.body { card } else { nil } }
    }

    /// The cards, and the ideas as the cards they make once tapped (spec 010, item 7): an idea's line shows its Counts
    /// as too.
    private func shown(_ store: ChatStore) -> [ProposedCard] {
        cards(store)
            + store.items.flatMap { item -> [ProposedCard] in
                if case .ideas(_, let ideas, _, _) = item.body { ideas } else { [] }
            }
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
