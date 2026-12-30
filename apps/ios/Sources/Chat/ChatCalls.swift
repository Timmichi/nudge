import Foundation
import NudgeUI
import OSLog
import OpenAPIRuntime

/// The chat's calls (specs/010-nudge-agent, plan "Proposed routes"). Only the server calls the AI; the phone sends your
/// words and saves through the same routes as making things by hand.
enum ChatCalls {
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// What Nudge answered a message.
    enum Answer: Equatable, Sendable {
        case cards(line: String, [ProposedCard], offerNote: Bool)
        /// "What should I do with Noah?": three ideas under their heading ("3 ideas for Noah"), shown as lines, each
        /// the promise card it makes once tapped, waiting for its day, for the friends the server says (spec 010, item
        /// 7).
        case ideas(line: String, [ProposedCard])
        /// "What can I do?" naming nobody: "Who's it for?" with these friends, the one most due first (spec 010, item
        /// 7).
        case who(friendIds: [String])
        case feedback(line: String, words: String)
        /// Talk first: Nudge's own words, the cards it offers to save under them (none while you're talking it over),
        /// and the days of the notes its words used (YYYY-MM-DD).
        case talk(line: String, [ProposedCard], notes: [String])
        case offTopic, cannotHelp, unclear, crisis, paused, dailyLimit, noConsent
    }

    /// Nudge's answer, and what the server says it looked at for it (spec 010, "What Nudge looked at").
    struct Told: Equatable, Sendable {
        let answer: Answer
        var looked: [Looked] = []
    }

    /// A line above Nudge's reply: "Looked at your notes about Noah" (with the friend), or "Checked your Saturday" with
    /// what code found on that day ("Sat, Dec 26: nothing else planned").
    struct Looked: Codable, Equatable, Sendable {
        let text: String
        let details: [String]
        let friendId: String?
    }

    /// One earlier turn of the open chat, oldest first.
    struct Turn: Equatable, Sendable {
        enum From: String, Sendable { case you, nudge }
        let from: From
        let text: String
    }

    /// The longest message Nudge takes (spec 010, decision 9).
    static let longest = 2000

    /// A message's length as the server counts it: an emoji is one.
    static func length(_ text: String) -> Int { text.unicodeScalars.count }

    /// The most friends picked with @ a message takes (the route's limit).
    static let friendsPicked = 20

    /// The most turns sent back, and the longest each may be in UTF-16 units (the route's limits).
    static let turnsSent = 20
    static let turnLongest = 2000

    /// An open card sent with a message, so a change can name it: `ref` is its chat item's id.
    struct OpenCard: Equatable, Sendable {
        let ref: String
        let card: ProposedCard
    }

    /// The most open cards sent (the latest; 10, so a chat's 3 ideas don't push out the card being changed), and the
    /// route's limits on each, so a card edited by hand never makes the message a 400.
    static let openCardsSent = 10
    private typealias SentCard = Operations.tellNudge.Input.Body.jsonPayload.cardsPayloadPayload

    private static func sentCard(_ open: OpenCard) -> SentCard {
        let card = open.card
        let details = String(card.details.prefix(utf16: 500))
        return SentCard(
            ref: open.ref, kind: card.kind == .reminder ? .reminder : .promise,
            what: String(card.what.prefix(utf16: 200)),
            details: details.isEmpty ? nil : details, day: card.kind == .promise ? card.day : nil,
            time: card.kind == .promise ? card.time : nil, happensOn: card.kind == .reminder ? card.day : nil,
            _repeat: card.day.flatMap { day in card.repeats?.pick.map { .init(value1: $0.sent(from: day)) } },
            countsAs: card.kind == .promise ? SentCard.countsAsPayload(rawValue: card.countsAs) : nil,
            friendIds: Array(card.friendIds.prefix(20)),
            unknownNames: card.unknownNames.isEmpty
                ? nil : card.unknownNames.prefix(20).map { String($0.prefix(utf16: 100)) },
            pings: card.pings.prefix(20).map { .init(day: $0.day, time: $0.time) },
            // The guess goes back, so a change that leaves the day or time keeps its "?" (the server keeps it).
            guessed: card.kind == .promise
                ? card.guessed.map {
                    .init(
                        day: $0.day.map { String($0.prefix(utf16: 40)) },
                        time: $0.time.map { String($0.prefix(utf16: 40)) })
                } : nil)
    }

    /// POST /v1/agent/messages. The action id makes a resend answer what it answered, with no second AI call.
    /// `.failed`: Nudge couldn't be reached (503, offline) or too many at once (429, `too_many`).
    static func tell(
        _ api: Client, actionId: String, text: String, spoken: Bool, friendIds: [String] = [], turns: [Turn],
        cards: [OpenCard] = []
    ) async -> Saving.Answer<Told> {
        let sent = turns.suffix(turnsSent).map {
            Operations.tellNudge.Input.Body.jsonPayload.turnsPayloadPayload(
                from: $0.from == .you ? .you : .nudge, text: String($0.text.prefix(utf16: turnLongest)))
        }
        do {
            switch try await api.tellNudge(
                body: .json(
                    .init(
                        actionId: actionId, text: text, spoken: spoken,
                        friendIds: friendIds.isEmpty ? nil : friendIds, turns: Array(sent),
                        cards: cards.isEmpty ? nil : cards.suffix(openCardsSent).map(sentCard))))
            {
            case .ok(let ok):
                let body = try ok.body.json
                let looked = (body.looked ?? []).map {
                    Looked(text: $0.text, details: $0.details, friendId: $0.friendId)
                }
                return .saved(Told(answer: answer(body), looked: looked))
            case .badRequest: return .refused("bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .serviceUnavailable: return .failed(neverLeft: false)
            case .undocumented(let status, _): return status == 429 ? .refused("too_many") : Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    static func answer(_ body: Components.Schemas.AgentAnswer) -> Answer {
        switch body.outcome {
        case .off_topic: return .offTopic
        case .cannot_help: return .cannotHelp
        case .unclear: return .unclear
        case .crisis: return .crisis
        case .paused: return .paused
        case .daily_limit: return .dailyLimit
        case .no_consent: return .noConsent
        case .answered: break
        }
        guard let answer = body.answer, let line = body.line else { return .cannotHelp }
        switch answer.kind {
        case .cards: return .cards(line: line, (answer.cards ?? []).map(card), offerNote: answer.offerNote == true)
        case .ideas:
            if let whoFor = answer.whoFor, answer.ideas?.isEmpty ?? true { return .who(friendIds: whoFor) }
            let ideas = (answer.ideas ?? []).map {
                ProposedCard(
                    kind: .promise, what: $0.text, details: $0.details, day: nil, time: nil,
                    countsAs: $0.countsAs.rawValue, friendIds: $0.friendIds ?? [], unknownNames: [], pings: [],
                    needed: ["day"])
            }
            return .ideas(line: line, ideas)
        case .feedback: return .feedback(line: line, words: answer.words ?? "")
        // Talk first: Nudge's own words, with what it offers to save under them (none while you're talking it over).
        case .talk: return .talk(line: line, (answer.cards ?? []).map(card), notes: answer.notes ?? [])
        }
    }

    private static func card(_ card: Components.Schemas.AgentAnswer.answerPayload.cardsPayloadPayload) -> ProposedCard {
        let kind = ProposedCard.Kind(rawValue: card.kind.rawValue) ?? .note
        return ProposedCard(
            kind: kind, what: (kind == .note ? card.line : card.what) ?? "", details: card.details ?? "",
            day: (kind == .reminder ? card.happensOn : card.day) ?? card._repeat?.value1.startsOn, time: card.time,
            countsAs: card.countsAs?.rawValue ?? "meet_up", friendIds: card.friendIds, unknownNames: card.unknownNames,
            pings: (card.pings ?? []).map { .init(day: $0.day, time: $0.time) }, needed: card.needed ?? [],
            guessed: kind == .promise ? card.guessed.map { .init(day: $0.day, time: $0.time) } : nil,
            repeats: card._repeat.map { .init(pick: RepeatPick($0.value1)) }, ref: card.ref)
    }

    /// POST /v1/agent/consent: Allow (true) or Not now (false), with the version of the words the sheet showed.
    static func consent(_ api: Client, allow: Bool) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.agentConsent(body: .json(.init(allow: allow, version: AgentConsentSheet.version))) {
            case .noContent: return .saved(.init())
            case .badRequest: return .refused("bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/agent/saved after a card from Nudge's answer is saved: which fields you changed first, so a field changed
    /// often shows where Nudge should ask instead (spec 010, `ai_calls.saved_cards`). Field names only.
    static func cardSaved(_ api: Client, _ proposed: ChatItem.Proposed, kind: ProposedCard.Kind, edited: [String]) async
        -> Saving.Answer<Saving.Saved>
    {
        typealias Body = Operations.chatCardSaved.Input.Body.jsonPayload
        guard let kind = Body.kindPayload(rawValue: kind.rawValue) else { return .refused("bad_request") }
        let body = Body(
            actionId: proposed.actionId, card: proposed.place, kind: kind,
            edited: edited.compactMap(Body.editedPayloadPayload.init(rawValue:)))
        do {
            switch try await api.chatCardSaved(body: .json(body)) {
            case .noContent: return .saved(.init())
            // The server says this card wasn't in that answer: a mismatch to find, so it's logged.
            case .badRequest:
                log.error("chat card saved: the server had no such card")
                return .refused("bad_request")
            case .notFound:
                log.error("chat card saved: the server had no such message")
                return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/reminders with the app's action id, so a resend makes no second reminder. A promise's "remind me at
    /// 6" is saved this way too, beside the promise.
    static func makeReminder(_ api: Client, actionId: String, _ card: ProposedCard) async -> Saving.Answer<Saving.Saved>
    {
        let details = card.details.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch try await api.makeReminder(
                body: .json(
                    .init(
                        actionId: actionId, friendId: card.friendIds.first, what: card.what,
                        details: details.isEmpty ? nil : details, happensOn: card.day,
                        pings: card.pings.map { .init(day: $0.day, time: $0.time) })))
            {
            case .ok, .created: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            // Only with fromBubbleId (Remind me instead), which the chat doesn't send yet: the nudge couldn't be
            // Skipped (not_open, not_skippable), so nothing was made.
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "not_open")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /v1/notes/today/lines/batch: lines into today's note, all or none, each with its action id so a resend
    /// saves nothing twice. `crisis` when the words mention suicide or self-harm (nothing saved); `note_full` when
    /// today's note has no room; `in_recently_deleted` when today's page is in Recently deleted.
    static func addLines(_ api: Client, _ lines: [(actionId: String, text: String, friendIds: [String])]) async
        -> Saving.Answer<Saving.Saved>
    {
        do {
            switch try await api.addNoteLines(
                body: .json(
                    .init(lines: lines.map { .init(actionId: $0.actionId, friendIds: $0.friendIds, text: $0.text) }))
            ) {
            case .ok, .created: return .saved(.init())
            case .unprocessableContent: return .refused("crisis")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "note_full")
            case .badRequest: return .refused("bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

extension ChatWords {
    /// "Too long for Nudge · 2,340 / 2,000" (Tim, 2026-12-16). Save as a note beside it comes with the Notes tab (F8).
    static func tooLong(_ count: Int) -> String {
        "Too long for Nudge · \(count.formatted()) / \(ChatCalls.longest.formatted()). Shorten it, then send it again."
    }
}
