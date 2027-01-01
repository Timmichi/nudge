import Foundation
import NudgeUI
import Observation

/// The chat with Nudge (specs/010-nudge-agent, tasks I5): what you sent, Nudge's lines and the cards it proposed, kept
/// on the phone until Clear chat, with a divider where each Nudge day starts (spec, "History"). Only today's part goes
/// back to Nudge. Sending goes through the server, which alone calls
/// the AI; saving a card goes through the same routes as making it by hand.
@MainActor @Observable final class ChatStore {
    private(set) var items: [ChatItem] = []
    /// What's in the chat's box. A message sent while Nudge is still answering, or while the consent sheet waits, stays
    /// here to send after (from /code-review: it was lost). With the friends picked in it.
    var words = MentionedText()
    /// The box's words alone. Set, it keeps the picks whose names are still in it.
    var draft: String {
        get { words.text }
        set {
            words.rewrite(newValue)
            cursor = words.end
        }
    }
    /// Where the cursor is in them.
    var cursor = NSRange()
    /// Nudge is working on an answer.
    private(set) var cooking = false
    /// The message waiting on the consent sheet (the server answered `no_consent`).
    var waitingOnConsent: Waiting?
    /// The consent's Allow is on its way.
    private(set) var allowing = false
    /// The crisis screen shows.
    var crisisShown = false
    /// Cards being saved, and the parts a message just changed (lit for a moment).
    private(set) var saving: Set<UUID> = []
    private(set) var lit: [UUID: Set<ChatPromisePart>] = [:]
    /// The pings the server gives a promise with none of its own, by its day and time ("2026-12-18 19:00").
    private var usualPings: [String: [ProposedCard.Ping]] = [:]
    /// Why a card's save didn't go through, shown on it.
    private(set) var problems: [UUID: String] = [:]
    /// "You already promised to call Mom on Fri.", asked before a promise card is saved.
    var secondPromise: SecondPromise?
    /// The save ids of promises sent: a resend may find the promise its first try made, so it never asks about it.
    private var sent: Set<String> = []
    /// The part of a card being changed by hand, while it is (`ChatEditing.swift`).
    var edit: Edit?
    /// The words or Details as they're typed in the box while it's the card's editor.
    var editWords = ""

    /// The card that waits for the question's answer.
    struct SecondPromise {
        let cardId: UUID
        let savedWords: String
        let asked: AlreadyPromised
    }

    /// A message sent and not answered yet: Try again resends it with the same action id.
    struct Waiting: Equatable, Codable {
        let actionId: String
        /// Your words in the chat.
        var you = UUID()
        let text: String
        /// The friends picked in it with @. Optional, so chats kept before it still load.
        var picks: [MentionedText.Mark]? = nil
        let spoken: Bool
        /// Retry: the answer (its action id) this one takes the place of, once it comes.
        var replacing: String? = nil
        /// A Retry asked again after 3 AM: your words and that answer are still in the part before, under this id.
        var before: UUID? = nil

        var words: MentionedText { MentionedText(text: text, marks: picks ?? []) }
    }
    /// The message Nudge is answering now.
    private var asking: Waiting?
    /// Messages whose answer won't show (stopped, or the chat was cleared or moved to a new day), still watched: help
    /// shows for words that need it whatever came after (spec 010, decision 5).
    private var dropped: [Waiting] = []
    /// The ones whose words are still in the chat: cleared ones never stay on the phone, and are never asked again.
    private var watched: [Waiting] { dropped.filter { message in items.contains { $0.id == message.you } } }
    /// The answer being asked for again: out of sight meanwhile, back if no new one comes.
    var retrying: String? { asking?.replacing }

    let api: Client
    private let defaults: UserDefaults
    private let now: () -> Date
    private let clock: any Clock<Duration>
    /// Your friends' names by id, for the cards and the change lines.
    var name: (String) -> String = { _ in "a friend" }
    /// A promise of a card's kind you already have open with one of its friends.
    var alreadyPromised: (ProposedCard) -> AlreadyPromised? = { _ in nil }
    /// Whether they're still your friend: the server refuses a message that picks someone who isn't.
    var isFriend: (String) -> Bool = { _ in true }
    /// Today's date on the server, for "Today" and "Sat 28".
    var today: () -> String = { ChatDay.of(.now) }
    /// After a card is saved, so Today, Coming up and Friends read again.
    var afterSave: () async -> Void = {}
    /// After a saved card that leads to a notification: HomeView asks iOS's question (specs/012-reminders, decision 7).
    var askToNotify: () -> Void = {}
    /// The last message that got no answer, for Try again.
    private(set) var unanswered: Waiting?

    /// Where the chat is kept: one per account, so another account on this phone never sees it.
    private let key: String
    /// The Nudge day the chat is on: past 3 AM it moves on, and the next message starts the day's part.
    private(set) var day = ""
    /// Bumped by Clear chat, so an answer to a message sent before it is dropped.
    private var generation = 0
    /// When you last sent Nudge a message: within the hour the action bar opens the whole chat.
    private var lastSent: Date?
    /// Nudge's reply being typed out (spec 010, "Word by word"): its id, and how many of its words
    /// show.
    struct Typing: Equatable {
        let id: UUID
        var shown: Int
    }
    private(set) var typing: Typing?
    private var typer: Task<Void, Never>?

    init(
        api: Client, account: String = "", defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.api = api
        self.key = "chat-\(account)"
        self.defaults = defaults
        self.now = now
        self.clock = clock
        load()
    }

    // MARK: Keeping it on the phone

    private struct Kept: Codable {
        let day: String
        let items: [ChatItem]
        /// The box, so words given back are still there after the app closes (from /code-review).
        var draft: String?
        var picks: [MentionedText.Mark]?
        /// When you last sent a message. Optional, so chats kept before it still load.
        var lastSent: Date?
        /// The message with no answer yet, and those whose answer won't show, for `checkForHelp`.
        var unanswered: Waiting?
        var dropped: [Waiting]?
    }

    /// The chat as it was, every day of it. A chat kept before the dividers was all one day, `kept.day`: it gets its
    /// divider.
    private func load() {
        day = ChatDay.of(now())
        guard let data = defaults.data(forKey: key), let kept = try? JSONDecoder().decode(Kept.self, from: data)
        else { return }
        items = kept.items
        if !items.isEmpty, !items.contains(where: \.isDay) { items.insert(ChatItem(body: .day(kept.day)), at: 0) }
        words = MentionedText(text: kept.draft ?? "", marks: kept.picks ?? [])
        lastSent = kept.lastSent
        dropped = kept.dropped ?? []
        guard let waiting = kept.unanswered else { return }
        // Closed while Nudge answered: Try again gets the answer it had, until the next day.
        removeTryAgain()
        guard kept.day == day else { return dropped.append(waiting) }
        unanswered = waiting
        say(ChatWords.unreachable)
    }

    func keep() {
        // A part still open is kept as it was: a pick nobody kept never outlives the app (from /code-review).
        var kept = items
        if let edit, let index = kept.firstIndex(where: { $0.id == edit.cardId }) {
            kept[index].body = .card(edit.before, saved: nil)
        }
        let chat = Kept(
            day: day, items: kept, draft: draft, picks: words.marks, lastSent: lastSent,
            unanswered: asking ?? unanswered,
            dropped: watched)
        if let data = try? JSONEncoder().encode(chat) { defaults.set(data, forKey: key) }
    }

    /// Clear chat, from the menu after its confirm: every message on this phone goes, with the words not sent yet; what
    /// was saved stays.
    func clear() {
        dropWaiting()
        items = []
        draft = ""
        edit = nil
        editWords = ""
        lastSent = nil
        day = ChatDay.of(now())
        defaults.removeObject(forKey: key)
    }

    /// Sign-out: the chat goes, and nothing from it shows to whoever signs in next.
    func forget() {
        clear()
        dropped = []
    }

    /// Past 3 AM: a new Nudge day, even with the app open all night (from /code-review). What's there stays, as the
    /// days before; Nudge starts fresh, reading only what comes after the new day's divider (spec 010, "What the AI
    /// reads"). An answer still on its way, or the OK still waiting, belongs to yesterday and is dropped.
    func startFreshIfNewDay() {
        let today = ChatDay.of(now())
        guard day != today else { return }
        leave()
        day = today
        dropWaiting()
        keep()
    }

    /// An answer on its way is dropped when it comes (help still shows), and nothing waits to be sent.
    private func dropWaiting() {
        generation += 1
        // Its "Try again" goes with it: tapped later it would do nothing.
        if let unanswered {
            dropped.append(unanswered)
            removeTryAgain()
        }
        stopTyping()
        unanswered = nil
        problems = [:]
        cooking = false
        dropAnswer()
        waitingOnConsent = nil
    }

    private func dropAnswer() {
        if let asking { dropped.append(asking) }
        asking = nil
    }

    /// The answer to a dropped message: help, if the words need it, or nothing. One that never came is asked for again
    /// the next time the app opens.
    private func help(_ answer: Saving.Answer<ChatCalls.Told>, for message: Waiting) {
        guard dropped.contains(message) else { return }
        switch answer {
        case .saved, .refused("bad_request"), .refused("not_found"): dropped.removeAll { $0 == message }
        case .refused, .failed: return
        }
        // Refused after all: it stops going back.
        if case .saved(let told) = answer, told.answer.isRefusal,
            let index = items.firstIndex(where: { $0.id == message.you })
        {
            items[index].unreached = nil
        }
        if case .saved(let told) = answer, case .crisis = told.answer { crisis(message) } else { keep() }
    }

    /// The app opened: messages whose answer never came are asked again with the same action id, so the server gives the
    /// answer it already had, with no second AI call. The one you can still try again, which only shows help here, and
    /// two of the others each time: the server takes five a minute, and you may be about to send one.
    func checkForHelp() async {
        // A chat open all night starts the day here, unless a message in it still waits for you: Try again and the
        // Allow card stay, and start it when tapped.
        if unanswered == nil, !busy { startFreshIfNewDay() }
        for message in (watched.suffix(2) + [unanswered].compactMap(\.self)).reversed() {
            // The chat may have been cleared, or this one answered, while the one before was asked.
            guard message == unanswered || watched.contains(message) else { continue }
            // With the chat before it, as Try again sends it: the server keeps the first answer it gives. After 3 AM
            // that's none of it.
            let chat = message == unanswered && ChatDay.of(now()) == day ? chatBefore(message) : []
            let answer = await tell(message, after: chat)
            if message == unanswered, case .saved(let told) = answer, case .crisis = told.answer {
                unanswered = nil
                removeTryAgain()
                crisis(message)
            } else {
                help(answer, for: message)
                // Still no answer: the ones before it go first the next time.
                guard let index = dropped.firstIndex(of: message) else { continue }
                dropped.insert(dropped.remove(at: index), at: 0)
                keep()
            }
        }
    }

    /// Today's part of the chat: after today's divider. Nothing before it goes back to Nudge.
    var todays: ArraySlice<ChatItem> {
        guard let divider = items.lastIndex(where: \.isDay) else { return items[...] }
        guard case .day(day) = items[divider].body else { return items[items.endIndex...] }
        return items[(divider + 1)...]
    }

    /// The chat's items from days before today: their cards show as one line.
    var earlier: Set<UUID> { Set(items[..<todays.startIndex].map(\.id)) }

    /// The day's divider goes in before its first message.
    private func startTheDay() {
        let last = items.last { $0.isDay }
        if case .day(day) = last?.body { return }
        items.append(ChatItem(body: .day(day)))
    }

    /// Tapping the action bar opens the whole chat where you left it within an hour of your last message, and the
    /// light open (the box alone over Today) the first time, after an hour with no message, and on a new Nudge day
    /// (spec 010, "Light or the whole chat"). Past 3 AM it starts fresh first.
    func reopens() -> Bool {
        startFreshIfNewDay()
        // Words put back in the box ("Your words are still here.") reopen it too, so the bar never hides them.
        if !draft.isEmpty { return true }
        // Sent before 3 AM is yesterday's, however short ago.
        guard let lastSent, !items.isEmpty, ChatDay.of(lastSent) == day else { return false }
        return now().timeIntervalSince(lastSent) < Self.wholeChatFor
    }

    /// How long after your last message the action bar still opens the whole chat.
    static let wholeChatFor: TimeInterval = 3600

    // MARK: Sending

    /// The box when a suggestion last filled it, and your own words in it then.
    private var filled: (box: String, yours: String)?

    /// A suggestion fills the box, after any words of yours already there; another one tapped takes its place.
    func fill(_ words: String) {
        let yours = if let filled, filled.box == draft { filled.yours } else { draft }
        draft = yours.isEmpty ? words : yours + "\n" + words
        filled = (box: draft, yours: yours)
    }

    /// The open chat as the next message sends it back: what Nudge answered, its answers, and what never reached it. A
    /// message Nudge refused (can't help, off topic, crisis) never goes back. An offer you turned down goes back as you
    /// saying "not now" to it, and a card you saved as "saved", so Nudge doesn't offer either again (talk first).
    var turns: [ChatCalls.Turn] { turns(todays) }

    private func turns(_ items: some Sequence<ChatItem>) -> [ChatCalls.Turn] {
        items.compactMap { item in
            switch item.body {
            case .you(let text, let answered, _) where answered || item.unreached == true: .init(from: .you, text: text)
            case .nudge(_, _, let turn?), .ideas(_, _, _, let turn): .init(from: .nudge, text: turn)
            case .card(let card, nil) where card.notNow == true:
                .init(from: .you, text: "not now: " + ChatWords.turn(card, name: name))
            case .card(let card, .some): .init(from: .you, text: "saved: " + ChatWords.turn(card, name: name))
            default: nil
            }
        }
    }

    /// The chat's open promises and reminders, not yet saved, each with its chat item's id as its ref: a change comes
    /// back naming the card it replaces (Tim, 2026-12-17).
    var openCards: [ChatCalls.OpenCard] { openCards(todays) }

    private func openCards(_ items: some Sequence<ChatItem>) -> [ChatCalls.OpenCard] {
        items.compactMap { item in
            guard case .card(let card, nil) = item.body, card.kind != .note else { return nil }
            return .init(ref: item.id.uuidString, card: card)
        }
    }

    /// Today's chat as `message` goes with it: asked again, it isn't also an earlier turn, and nor is the answer it
    /// replaces.
    private func chatBefore(_ message: Waiting) -> [ChatItem] {
        todays.filter { $0.id != message.you && (message.replacing == nil || $0.actionId != message.replacing) }
    }

    /// Nudge is answering, or the consent sheet waits: a new message waits in the box.
    var busy: Bool { cooking || waitingOnConsent != nil }

    /// Sends `text` to Nudge: your words go in the chat at once, then Nudge's answer. While busy they go in the box.
    func send(_ text: String, spoken: Bool = false) async {
        await send(MentionedText(text: text), spoken: spoken)
    }

    /// The same, with the friends picked in it.
    func send(_ typed: MentionedText, spoken: Bool = false) async {
        let message = typed.trimmed
        guard !message.text.isEmpty else { return }
        // Nothing goes to Nudge while a part of a card is open (spec 010, "No jumping").
        guard !busy, edit == nil else {
            // After anything already in the box, never over it (from /code-review).
            words = words.followed(by: message, atMost: ChatCalls.friendsPicked)
            cursor = words.end
            return
        }
        startFreshIfNewDay()
        lastSent = now()
        await ask(Waiting(actionId: UUID().uuidString, text: message.text, picks: message.marks, spoken: spoken))
    }

    /// Whether "Couldn't reach Nudge" offers Try again. After a Retry, only while the old answer can still be replaced:
    /// once its card is saved, a new one would offer it twice.
    var canTryAgain: Bool {
        guard let old = unanswered?.replacing else { return unanswered != nil }
        return items.contains { $0.id == retryable && $0.actionId == old }
    }

    /// Try again on "Couldn't reach Nudge": the same message, with the same action id. Its words move under anything
    /// you did since (an idea tapped), so the answer comes under them.
    func tryAgain() async {
        guard canTryAgain, let unanswered, !cooking else { return }
        removeTryAgain()
        if let index = items.firstIndex(where: { $0.id == unanswered.you }), unanswered.replacing == nil {
            items.append(items.remove(at: index))
        }
        await ask(unanswered)
    }

    private func removeTryAgain() {
        items.removeAll { if case .nudge(ChatWords.unreachable, false, nil) = $0.body { true } else { false } }
    }

    /// Asks the server, with the chat before it. The phone's list of friends can be behind: a message refused for a friend
    /// who's gone is asked again with its words alone, so they never stop it (spec 010).
    private func tell(_ message: Waiting, after chat: [ChatItem]) async -> Saving.Answer<ChatCalls.Told> {
        func answer(_ friendIds: [String]) async -> Saving.Answer<ChatCalls.Told> {
            await ChatCalls.tell(
                api, actionId: message.actionId, text: message.text, spoken: message.spoken, friendIds: friendIds,
                turns: turns(chat), cards: openCards(chat))
        }
        let picked = message.words.friendIds.filter(isFriend)
        let first = await answer(picked)
        guard case .refused("bad_request") = first, !picked.isEmpty else { return first }
        return await answer([])
    }

    private func ask(_ waiting: Waiting) async {
        var message = waiting
        message.picks?.removeAll { !isFriend($0.friendId) }
        if ChatDay.of(now()) != day {
            // Try again or Allow after 3 AM: your words move to today's part, or the answer would land in yesterday's.
            // After a Retry they stay in yesterday's too, over the answer they had.
            startFreshIfNewDay()
            lastSent = now()
            dropped.removeAll { $0 == waiting }
            if waiting.replacing == nil {
                let first = ChatItem.Body.nudge(line: ChatWords.answerFirst, fromAI: false, turn: nil)
                items.removeAll { $0.id == waiting.you || $0.body == first }
                dropEmptyDays()
            } else {
                message.before = waiting.you
            }
            message.you = UUID()
            message.replacing = nil
        }
        let you = message.you
        if let unanswered, unanswered != waiting {
            dropped.append(unanswered)
            // The same words typed again replace it: sent twice, the first would hide the question they answer.
            if let index = items.firstIndex(where: { $0.id == unanswered.you }),
                unanswered.text.caseInsensitiveCompare(message.text) != .orderedSame
            {
                items[index].unreached = true
            }
        }
        unanswered = nil
        let before = chatBefore(message)
        if !items.contains(where: { $0.id == you }) {
            startTheDay()
            items.append(
                ChatItem(id: you, body: .you(text: message.text, answered: false, change: nil), picks: message.picks))
        }
        cooking = true
        asking = message
        keep()
        let asked = generation
        let answer = await tell(message, after: before)
        // Stop, Clear chat, a sign-out or 3 AM while Nudge answered: the answer belongs to a chat that's gone.
        guard asked == generation else { return help(answer, for: message) }
        cooking = false
        asking = nil
        switch answer {
        case .saved(let told):
            if let old = message.replacing, told.answer.isNew { items.removeAll { $0.actionId == old } }
            await show(told.answer, to: message, you: you)
            if let index = items.lastIndex(where: { $0.actionId == message.actionId && $0.isReply }) {
                if !told.looked.isEmpty { items[index].looked = told.looked }
                typeOut(items[index])
            }
        case .refused("too_many"):
            // Its words were never read: asked again later, so help still shows.
            dropped.append(message)
            say(ChatWords.tooMany)
        case .refused, .failed:
            unanswered = message
            say(ChatWords.unreachable)
        }
        keep()
    }

    /// Nudge's line and its cards: a card that changes one already in the chat changes it in place, and the line goes
    /// above the new cards it introduces.
    private func showCards(
        line: String, _ cards: [ProposedCard], to message: Waiting, you: UUID, notes: [String] = [], talk: Bool = false
    ) {
        // An answer to a message sent before a part was opened: the part closes first, as a tap on the chat would, so
        // the message never changes a card under your hands.
        leave()
        answered(you)
        place(cards, you: you, actionId: message.actionId)
        let turn = ([line] + cards.map { ChatWords.turn($0, name: name) }).joined(separator: "\n")
        let said = ChatItem(
            actionId: message.actionId, body: .nudge(line: line, fromAI: true, turn: turn),
            notes: notes.isEmpty ? nil : notes, talk: talk ? true : nil)
        // Every card of the answer is at the end now, new, changed or the same again: the line goes over them.
        items.insert(said, at: items.count - cards.count)
    }

    private func show(_ answer: ChatCalls.Answer, to message: Waiting, you: UUID) async {
        switch answer {
        case .ideas(let heading, let ideas):
            leave()
            answered(you)
            let turn = ([heading] + ideas.map { ChatWords.ideaTurn($0, name: name) }).joined(separator: "\n")
            items.append(
                ChatItem(
                    actionId: message.actionId, body: .ideas(heading: heading, ideas: ideas, picked: [], turn: turn)))
        case .who(let friendIds):
            leave()
            answered(you)
            // It goes back with the next message, so the answer ("Noah", "Just me") is read as the answer.
            items.append(ChatItem(body: .nudge(line: ChatWords.whoFor, fromAI: false, turn: ChatWords.whoFor)))
            items.append(ChatItem(body: .who(friendIds: friendIds)))
        case .cards(let line, let cards, _):
            showCards(line: line, cards, to: message, you: you)
        case .talk(let line, let cards, let notes):
            // Talk first: shown as cards are, each marked as offered, so its buttons are Promise it and Not now, with
            // the days of the notes Nudge's words used under them.
            let offered = cards.map {
                var card = $0
                card.offered = true
                return card
            }
            showCards(line: line, offered, to: message, you: you, notes: notes, talk: true)
        case .feedback(let line, let words):
            answered(you)
            items.append(ChatItem(actionId: message.actionId, body: .nudge(line: line, fromAI: true, turn: line)))
            items.append(ChatItem(actionId: message.actionId, body: .feedback(words: words, sent: false)))
        case .offTopic:
            say(ChatWords.offTopic)
            items.append(ChatItem(body: .suggestions(Array(ChatWords.suggestions(friends: []).prefix(2)))))
        case .cannotHelp: say(ChatWords.cannotHelp)
        case .unclear: say(ChatWords.unclear)
        case .paused: say(ChatWords.paused)
        case .crisis:
            crisis(message)
        case .dailyLimit: giveBack(message, why: ChatWords.cantAnswerNow)
        case .noConsent: waitingOnConsent = message
        }
    }

    /// No line and no card, and the words aren't kept, nor any answer they had before (spec 010, decision 5).
    private func crisis(_ message: Waiting) {
        leave()
        for id in [message.you, message.before] {
            guard let you = items.firstIndex(where: { $0.id == id }) else { continue }
            let next = items[(you + 1)...].firstIndex { $0.isYourLine || $0.isDay }
            items.removeSubrange(you..<(next ?? items.endIndex))
        }
        dropEmptyDays()
        keep()
        crisisShown = true
    }

    /// A day's divider goes with its last words.
    private func dropEmptyDays() {
        let days = items.indices.filter { items[$0].isDay && ($0 + 1 == items.count || items[$0 + 1].isDay) }
        for index in days.reversed() { items.remove(at: index) }
    }

    private func answered(_ you: UUID) {
        guard let index = items.firstIndex(where: { $0.id == you }),
            case .you(let text, _, let change) = items[index].body
        else { return }
        items[index].body = .you(text: text, answered: true, change: change)
    }

    /// Types out Nudge's reply word by word, about 40 words a second and never longer than 1.5 seconds in all; its
    /// cards are there from the first word. The answer is whole and checked already: nothing shown is taken back.
    private func typeOut(_ item: ChatItem) {
        guard case .nudge(let line, true, _) = item.body else { return }
        let words = ReplyFormat.wordCount(line)
        guard words > 1 else { return }
        let step = Duration.seconds(min(1.0 / 40, 1.5 / Double(words)))
        stopTyping()
        typing = Typing(id: item.id, shown: 0)
        let clock = clock
        typer = Task {
            for shown in 1..<words {
                try? await clock.sleep(for: step)
                guard !Task.isCancelled, typing?.id == item.id else { return }
                typing?.shown = shown
            }
            try? await clock.sleep(for: step)
            if !Task.isCancelled, typing?.id == item.id { typing = nil }
        }
    }

    private func stopTyping() {
        typer?.cancel()
        typer = nil
        typing = nil
    }

    /// Stop while Nudge works (spec 010, "Word by word"): its answer is dropped when it comes. Your message stays, not
    /// answered, so it never goes back to Nudge; it still counts toward the day's 100 on the server.
    func stop() {
        guard cooking else { return }
        generation += 1
        cooking = false
        dropAnswer()
        keep()
    }

    /// The newest talk reply, while it answers your newest message, nothing of it is saved and every card under it is its
    /// own: Retry goes under it (spec 010, "Copy and Retry").
    var retryable: UUID? {
        let isYou = { (item: ChatItem) in if case .you = item.body { true } else { false } }
        guard let reply = todays.lastIndex(where: { $0.talk == true }),
            let you = items[..<reply].lastIndex(where: isYou), case .you(_, true, nil) = items[you].body,
            !items[(reply + 1)...].contains(where: isYou)
        else { return nil }
        // Saved, or being saved: a second answer would offer it again. An earlier answer's card shown again stays when
        // this reply goes, so the new one would offer it twice.
        let kept = items[(reply + 1)...].contains {
            guard case .card(_, let saved) = $0.body else { return false }
            return saved != nil || saving.contains($0.id) || $0.actionId != items[reply].actionId
        }
        return kept ? nil : items[reply].id
    }

    /// Retry: the same message asked again, with a new action id, so it counts toward the day's 100. The new reply
    /// takes the old one's place, with its cards; when none comes, the old one is still there (from /code-review).
    func retry() async {
        startFreshIfNewDay()
        guard !busy, edit == nil, let id = retryable, let reply = items.firstIndex(where: { $0.id == id }),
            let you = items[..<reply].lastIndex(where: { if case .you = $0.body { true } else { false } }),
            case .you(let text, _, _) = items[you].body
        else { return }
        if typing?.id == id { stopTyping() }
        lastSent = now()
        await ask(
            Waiting(
                actionId: UUID().uuidString, you: items[you].id, text: text, picks: items[you].picks, spoken: false,
                replacing: items[reply].actionId))
    }

    /// One of the app's own lines in the chat (never sent back to Nudge).
    func say(_ line: String) { items.append(ChatItem(body: .nudge(line: line, fromAI: false, turn: nil))) }

    /// Each card changes the open card from before this answer that it names by ref, or else that it's the same thing
    /// as (an answer with no ref); any other is added. The first change gets the line under your words, for its Undo.
    /// A new or changed card takes the message's `actionId`, for Report. A changed card, or the same card again,
    /// moves down under this answer's line, so the line is never left alone with its card out of sight ("Here's the
    /// updated reminder." with the reminder four cards up; Tim on staging, 2026-12-16 and 2026-12-22).
    private func place(_ cards: [ProposedCard], you: UUID, actionId: String) {
        // Only today's cards (Nudge starts fresh each day), and only from earlier answers: two cards for Noah in one
        // answer are two cards (from /code-review).
        let start = todays.startIndex
        var earlier = items.count
        // Each earlier card answers to one card of this answer at most.
        var claimed: Set<UUID> = []
        for (place, answered) in cards.enumerated() {
            var card = answered
            let proposed = ChatItem.Proposed(actionId: actionId, place: place, card: answered)
            card.ref = nil
            let unclaimed = { (item: ChatItem) -> ProposedCard? in
                guard !claimed.contains(item.id), case .card(let shown, nil) = item.body else { return nil }
                return shown
            }
            // The same kind only: a promise made a reminder is a new card, as by matching (from /code-review).
            let named = answered.ref.flatMap { ref in
                items[start..<earlier].lastIndex { item in
                    item.id.uuidString == ref && unclaimed(item)?.kind == card.kind
                }
            }
            let found = named ?? items[start..<earlier].lastIndex { unclaimed($0)?.isSameThing(as: card) == true }
            guard let found, case .card(let before, _) = items[found].body else {
                items.append(ChatItem(actionId: actionId, body: .card(card, saved: nil), proposed: proposed))
                continue
            }
            claimed.insert(items[found].id)
            // Nudge never sees a part of the day you picked, so its answer can't mean to take it off; a time replaces it.
            // Before the repeat's check, which asks what else this answer changed.
            if card.time == nil { card.partOfDay = before.partOfDay }
            if before.repeatsRow != nil, card.repeatsRow == nil {
                if before.needsRepeat, parts(changedFrom: before, to: card) != [.repeats] {
                    // "At 7" doesn't answer "Repeats?", so it still asks; "only once" changes nothing else, and does.
                    card.needed.append("repeats")
                } else {
                    // No longer repeating: its row stays and says Never, so the card doesn't jump.
                    card.repeats = .init(pick: nil)
                }
            }
            let changed = parts(changedFrom: before, to: card)
            // An unchanged card's earlier line goes with it (the new line says it again); a changed card's stays, so the
            // chat still shows how the card got here, and its turn still goes back (from /code-review).
            let open = moveDown(found, earlier: &earlier, dropLine: changed.isEmpty)
            guard !changed.isEmpty else {
                // Nothing to change. It takes the answer's guess: "sometime this weekend" for the same Sat shows the
                // "?" (from /code-review).
                if case .card(var shown, let saved) = items[open].body, shown.guessed != card.guessed {
                    shown.guessed = card.guessed
                    items[open].body = .card(shown, saved: saved)
                }
                continue
            }
            // A change keeps the card an offer, and keeps its Not now.
            card.offered = card.offered ?? before.offered
            card.notNow = card.notNow ?? before.notNow
            let id = items[open].id
            let beforeActionId = items[open].actionId
            items[open].body = .card(card, saved: nil)
            items[open].actionId = actionId
            // Your changes so far stay yours, though they come back on Nudge's new card; a field this answer set itself
            // is Nudge's again.
            var replaced = proposed
            if let earlier = items[open].proposed {
                let nudges = Self.edited(from: answered, to: before)
                replaced.byHand = Self.ordered(earlier.byHand + Self.edited(from: earlier.card, to: before))
                    .filter { !nudges.contains($0) }
            }
            items[open].proposed = replaced
            light(id, changed)
            if let index = items.firstIndex(where: { $0.id == you }),
                case .you(let text, let answered, nil) = items[index].body
            {
                let words = ChatWords.change(from: before, to: card, today: today(), name: name)
                items[index].body = .you(
                    text: text, answered: answered,
                    change: .init(
                        words: words, cardId: id, before: before, after: card, beforeActionId: beforeActionId))
            }
        }
    }

    /// Moves the card at `open`, from before this answer, to the end, under the answer's line; answers where it is now.
    /// With `dropLine`, its earlier line, left with no card under it, goes too: the new line says it again (from
    /// /code-review).
    private func moveDown(_ open: Int, earlier: inout Int, dropLine: Bool) -> Int {
        items.append(items.remove(at: open))
        earlier -= 1
        guard dropLine else { return items.count - 1 }
        let nextIsCard = open < earlier && { if case .card = items[open].body { true } else { false } }()
        // A tapped idea's "Here's a plan." too: left alone it would offer a "Which day works?" that's done.
        if open > 0, case .nudge(let line, let fromAI, _) = items[open - 1].body,
            fromAI || line == ChatWords.plan, !nextIsCard
        {
            items.remove(at: open - 1)
            earlier -= 1
        }
        return items.count - 1
    }

    // MARK: Ideas

    /// Tapping an idea (spec 010, item 7): its line keeps a tick, your words say it, and its card comes under "Here's a
    /// plan." with the day to pick. Not while Nudge answers or a part of a card is open: nothing moves under you.
    func pickIdea(_ index: Int, in id: UUID) {
        guard !busy, edit == nil, let at = items.firstIndex(where: { $0.id == id }),
            case .ideas(let heading, let ideas, let picked, let turn) = items[at].body, ideas.indices.contains(index),
            !picked.contains(index)
        else { return }
        items[at].body = .ideas(heading: heading, ideas: ideas, picked: picked + [index], turn: turn)
        let card = ideas[index]
        let actionId = items[at].actionId
        // An idea from a day before, tapped today: it starts today's part, so its card goes back to Nudge with it.
        startFreshIfNewDay()
        startTheDay()
        items.append(ChatItem(body: .you(text: card.what, answered: true, change: nil)))
        items.append(
            ChatItem(
                actionId: actionId,
                body: .nudge(line: ChatWords.plan, fromAI: false, turn: ChatWords.pickedTurn(card, name: name))))
        items.append(ChatItem(actionId: actionId, body: .card(card, saved: nil)))
        keep()
    }

    // MARK: Consent

    /// Allow on the consent sheet: saved, then the waiting message goes on with its own action id.
    func allow() async {
        guard let waiting = waitingOnConsent, !allowing else { return }
        allowing = true
        let answer = await ChatCalls.consent(api, allow: true)
        allowing = false
        // Clear chat, a sign-out or 3 AM meanwhile: the message is gone, and nothing is sent.
        guard waitingOnConsent == waiting else { return }
        guard case .saved = answer else {
            waitingOnConsent = nil
            unanswered = waiting
            say(ChatWords.unreachable)
            keep()
            return
        }
        waitingOnConsent = nil
        await ask(waiting)
    }

    /// Not now: Nudge's AI stays off, and nothing is sent or saved. Your message leaves the chat and goes back in the
    /// box, ahead of anything typed since, with a line saying why (spec 010, decision 8; Tim, 2026-12-16).
    func notNow() async {
        // Not while Allow is on its way: the message would be given back and sent too (from /code-review).
        guard let waiting = waitingOnConsent, !allowing else { return }
        waitingOnConsent = nil
        giveBack(waiting, why: ChatWords.needsYourOK)
        _ = await ChatCalls.consent(api, allow: false)
    }

    /// Send tapped while the consent card waits: the words stay in the box, and the chat says so once.
    func askToAnswerFirst() {
        let line = ChatItem.Body.nudge(line: ChatWords.answerFirst, fromAI: false, turn: nil)
        if items.last?.body != line { say(ChatWords.answerFirst) }
    }

    /// A message Nudge didn't read: out of the chat and back in the box, so nothing is lost and nothing is saved.
    private func giveBack(_ message: Waiting, why: String) {
        // Asked again, its words and the answer they had are still in the chat.
        guard message.replacing == nil else {
            say(why)
            return keep()
        }
        items.removeAll { $0.id == message.you }
        words = message.words.followed(by: words, atMost: ChatCalls.friendsPicked)
        cursor = words.end
        say(why)
        keep()
    }

    // MARK: Feedback

    /// Your words on a feedback card, changed before sending.
    func editFeedback(_ id: UUID, words: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .feedback(_, false) = items[index].body
        else { return }
        items[index].body = .feedback(words: words, sent: false)
        keep()
    }

    /// The mail sheet's Send: the card shrinks to one line.
    func feedbackSent(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .feedback(let words, false) = items[index].body
        else { return }
        items[index].body = .feedback(words: words, sent: true)
        keep()
    }

    // MARK: Saving a card

    /// Not now on an offered card (talk first): it stays, as "Not saved" with Promise it as a link, and goes back to
    /// Nudge as turned down (`turns`). Waits while a part of a card is open, as the save does.
    func leaveOffer(_ id: UUID) {
        guard edit == nil, let index = items.firstIndex(where: { $0.id == id }),
            case .card(var card, nil) = items[index].body
        else { return }
        card.notNow = true
        items[index].body = .card(card, saved: nil)
        // Turned down: why its save didn't go through no longer matters, and "Not saved" shows.
        problems[id] = nil
        keep()
    }

    /// The card's one button: saved through the same route as by hand, then the card shrinks to its one line. Each
    /// call carries the card's save id, so a retry never saves it twice. `another` is the answer to a second promise of
    /// one kind.
    func save(_ id: UUID, savedWords: String, another: Bool = false) async {
        guard let index = items.firstIndex(where: { $0.id == id }), case .card(let card, nil) = items[index].body,
            card.ready, !saving.contains(id), edit == nil
        else { return }
        // Warned once: Promise it again makes it, as the first may be called off or moved since.
        if card.kind == .promise, problems[id] != ChatWords.alreadyPromised, promisedHere(card, besides: id) {
            problems[id] = ChatWords.alreadyPromised
            return
        }
        // Not once that has warned: it's the same question.
        if card.kind == .promise, !another, problems[id] != ChatWords.alreadyPromised, !sent.contains(card.saveId),
            let asked = alreadyPromised(card)
        {
            secondPromise = SecondPromise(cardId: id, savedWords: savedWords, asked: asked)
            return
        }
        sent.insert(card.saveId)
        saving.insert(id)
        problems[id] = nil
        let api = api
        let answer = await Saving.send("chat card", pause: .seconds(1), clock: clock) {
            await Self.saveOnce(api, card, id: card.saveId)
        }
        saving.remove(id)
        switch answer {
        case .saved:
            if let index = items.firstIndex(where: { $0.id == id }) {
                var made = card
                made.savedPings = remindMe(card)
                items[index].body = .card(made, saved: savedWords)
                if let proposed = items[index].proposed {
                    let edited = Self.ordered(proposed.byHand + Self.edited(from: proposed.card, to: card))
                    // Never waited on: the card is saved whatever this answers. Tried again as a save is; the server
                    // keeps one entry per card, so a retry never counts twice.
                    let clock = clock
                    Task {
                        _ = await Saving.send("chat card saved", pause: .seconds(1), clock: clock) {
                            await ChatCalls.cardSaved(api, proposed, kind: card.kind, edited: edited)
                        }
                    }
                }
            }
            keep()
            await afterSave()
            // A repeating reminder's ping passed today still comes on its next date.
            let pings = card.kind == .reminder && card.pings.contains { card.repeats?.pick != nil || isAhead($0) }
            if card.kind == .promise || pings { askToNotify() }
        case .refused("crisis"): crisisShown = true
        case .refused("in_recently_deleted"): problems[id] = ChatWords.todaysPageDeleted
        case .refused("pings_out_of_reach"): problems[id] = InPlaceEdits.why("pings_out_of_reach")
        case .refused, .failed: problems[id] = ChatWords.couldntSave
        }
    }

    /// When a promise card's reminder pings, as its save makes it: its own pings still to come, else the server's usual
    /// ones, and none with no time of day. nil while the usual ones aren't read, or once one of them has passed.
    func remindMe(_ card: ProposedCard) -> [ProposedCard.Ping]? {
        if let saved = card.savedPings { return saved }
        // Each date of a repeat has its own, so one passed today still pings on the next.
        if card.repeats?.pick != nil { return pingsOfEachDate(card) }
        let ahead = card.pings.filter(isAhead)
        if !ahead.isEmpty { return ahead }
        guard let day = card.day, let when = card.time ?? card.partOfDay?.rawValue else { return [] }
        // One that has passed since it was read isn't what the save gets any more.
        guard let usual = usualPings["\(day) \(when)"], usual.allSatisfy({ Self.isAhead($0, of: now()) }) else {
            return nil
        }
        return usual
    }

    /// The pings each date of a repeating promise gets, said from the card's day: its own, else the usual ones for its
    /// time of day.
    func pingsOfEachDate(_ card: ProposedCard) -> [ProposedCard.Ping] {
        guard card.pings.isEmpty, card.when != nil, let day = card.day else { return card.pings }
        return TimeOfDay.usual(
            .init(
                text: "", details: "", countsAs: .meetUp, day: day, time: card.time, partOfDay: card.partOfDay,
                place: "", friendIds: [])
        ).map { .init(day: $0.day, time: $0.time) }
    }

    /// Reads the usual pings for a card with none of its own, once for each day and time. A failed read is tried again
    /// the next time the card shows. A card that repeats reads them too, for when it's changed back to one day.
    func readUsualPings(_ card: ProposedCard) async {
        guard card.kind == .promise, let day = card.day, let when = card.time ?? card.partOfDay?.rawValue,
            card.repeats?.pick != nil || remindMe(card) == nil,
            let read = await ReminderCalls.promiseDefaults(
                api, day: day, time: card.time, partOfDay: card.partOfDay)
        else { return }
        usualPings["\(day) \(when)"] = read.map { .init(day: $0.day, time: $0.time) }
            .filter { Self.isAhead($0, of: now()) }
    }

    func isAhead(_ ping: ProposedCard.Ping) -> Bool { Self.isAhead(ping, of: now()) }

    private nonisolated static func isAhead(_ ping: ProposedCard.Ping, of now: Date) -> Bool {
        ReminderWords.moment(ReminderItem.Ping(day: ping.day, time: ping.time)).map { $0 > now } ?? false
    }

    /// Another promise card in this chat already saved as this same promise (same words, a friend in common or nobody
    /// on either, same day and time): saving this one would make a second copy you could break (Tim's two "Call Ingrid
    /// about garden layout", staging 2026-12-22). Earlier days count too, and it holds after the app restarts.
    private func promisedHere(_ card: ProposedCard, besides id: UUID) -> Bool {
        items.contains { item in
            guard item.id != id, case .card(let saved, let words?) = item.body, saved.kind == .promise, !words.isEmpty
            else { return false }
            return saved.isSameThing(as: card) && saved.day == card.day && saved.when == card.when
        }
    }

    /// A promise is made as by hand, with the pings Nudge read from what was said ("remind me at 6") still to come, or
    /// else the server's default; a reminder and a note line go to their own routes. One that repeats is made as a
    /// repeat (specs/016-repeats), its pings counted from each of its dates.
    private nonisolated static func saveOnce(_ api: Client, _ card: ProposedCard, id: String) async
        -> Saving.Answer<Saving.Saved>
    {
        switch card.kind {
        case .note:
            return await ChatCalls.addLines(api, [(actionId: id, text: card.what, friendIds: card.friendIds)])
        case .reminder:
            if let day = card.day, let pick = card.repeats?.pick {
                let draft = ReminderDraft(
                    what: card.what, details: card.details, friendId: card.friendIds.first, happensOn: day,
                    pings: card.pings.map { .init(day: $0.day, time: $0.time) })
                return await RegularCalls.makeReminder(
                    api, actionId: id, draft, repeats: pick.sent(from: day), again: false
                ).map { _ in Saving.Saved() }
            }
            return await ChatCalls.makeReminder(api, actionId: id, card)
        case .promise:
            guard let day = card.day else { return .refused("no_day") }
            let fields = PromiseCalls.Fields(
                text: card.what, details: card.details, countsAs: card.kindOfPromise, day: day, time: card.time,
                partOfDay: card.partOfDay, place: "", friendIds: card.friendIds)
            if let pick = card.repeats?.pick {
                let pings = card.pings.map { ReminderItem.Ping(day: $0.day, time: $0.time) }
                return await RegularCalls.makeNew(
                    api, actionId: id, fields, first: nil, repeats: pick.sent(from: day),
                    // With no time of day there's no usual one, as on a new promise.
                    reminder: pings.isEmpty ? (card.when == nil ? .off : .on) : .pings(pings)
                ).map { _ in Saving.Saved() }
            }
            // A ping passed since Nudge answered is left out: the server refuses a ping in the past.
            let pings = card.pings.filter { isAhead($0, of: .now) }
                .map { ReminderItem.Ping(day: $0.day, time: $0.time) }
            return await PromiseCalls.make(api, id: id, fields, reminder: pings.isEmpty ? nil : .pings(pings))
                .map { _ in Saving.Saved() }
        }
    }

    // MARK: Changing a card by hand

    /// The card `id` shown as `card`, not saved yet.
    func replace(_ id: UUID, with card: ProposedCard) {
        guard let index = items.firstIndex(where: { $0.id == id }), case .card(_, nil) = items[index].body else {
            return
        }
        items[index].body = .card(card, saved: nil)
    }

    /// A change kept by hand: it glows like one by talking, with no line in the chat; an earlier change's Undo on this
    /// card then says it changed since (spec 010, "Keep or put back").
    func handChanged(_ id: UUID, from before: ProposedCard, to after: ProposedCard) {
        var card = after
        // A new save id, so a save that got no answer for the old fields is never taken as the new ones saved.
        card.saveId = UUID().uuidString
        replace(id, with: card)
        light(id, parts(changedFrom: before, to: after))
        for index in items.indices {
            if case .you(let text, let answered, var change?) = items[index].body, change.cardId == id, !change.undone {
                change.byHand = true
                items[index].body = .you(text: text, answered: answered, change: change)
            }
        }
        keep()
    }

    #if DEBUG
        /// `-sample-chat`: a chat with Nudge's "Dinner with Noah" card, two days from today, with no time, so the
        /// journey test can change a card without the AI (the local API has no AI key).
        func showSample() {
            if CommandLine.arguments.contains("-sample-history") { return showSampleHistory() }
            // Sent just now, so the bar opens the whole chat.
            lastSent = now()
            if CommandLine.arguments.contains("-sample-ideas") { return showSampleIdeas() }
            if CommandLine.arguments.contains("-sample-repeats") { return showSampleRepeats() }
            if CommandLine.arguments.contains("-sample-who") { return showSampleWho() }
            let card = ProposedCard(
                kind: .promise, what: "Dinner with Noah", details: "", day: LocalDay.adding(2, to: today()), time: nil,
                countsAs: "meet_up", friendIds: [], unknownNames: [], pings: [], needed: [])
            // Earlier lines first, so the card sits at the bottom of a full chat, as it does after a few messages.
            let earlier = ["What's on this week?", "Anything for Noah?", "Remind me to water the plants"].flatMap {
                [
                    ChatItem(body: .you(text: $0, answered: true, change: nil)),
                    ChatItem(body: .nudge(line: "Reminders are coming soon", fromAI: false, turn: nil)),
                ]
            }
            items =
                earlier + [
                    ChatItem(body: .you(text: "Dinner with Noah", answered: true, change: nil)),
                    ChatItem(body: .nudge(line: "Here's a plan.", fromAI: true, turn: "Here's a plan.")),
                    ChatItem(body: .card(card, saved: nil)),
                ]
        }

        /// `-sample-history` too: yesterday's chat, with a saved promise and a reminder not saved, so the journey test
        /// sees the days without waiting for 3 AM.
        private func showSampleHistory() {
            let yesterday = ChatDay.of(now().addingTimeInterval(-24 * 3600))
            let card = { (kind: ProposedCard.Kind, what: String) in
                ProposedCard(
                    kind: kind, what: what, details: "", day: yesterday, time: "19:00", countsAs: "meet_up",
                    friendIds: kind == .promise ? ["sample-priya"] : [], unknownNames: [], pings: [], needed: [])
            }
            items = [
                ChatItem(body: .day(yesterday)),
                ChatItem(body: .you(text: "Dinner with Priya Saturday at 7", answered: true, change: nil)),
                ChatItem(body: .nudge(line: "Here's the plan.", fromAI: true, turn: "Here's the plan.")),
                ChatItem(
                    body: .card(
                        card(.promise, "Dinner with Priya"), saved: "Promised · Dinner with Priya · Sat 7:00 PM")),
                ChatItem(
                    body: .card(
                        card(.promise, "Dinner at the new ramen place on 24th with Noah and Sam"),
                        saved: "Promised · Dinner at the new ramen place on 24th with Noah and Sam · Today, 7 PM")),
                ChatItem(body: .you(text: "Remind me to get Priya a card", answered: true, change: nil)),
                ChatItem(body: .nudge(line: "Here's a reminder.", fromAI: true, turn: "Here's a reminder.")),
                ChatItem(body: .card(card(.reminder, "Get Priya a card"), saved: nil)),
            ]
            keep()
        }

        /// `-sample-repeats` too: a promise and a reminder that repeat, and one Nudge can't tell about (specs/016-repeats,
        /// rule 10). The promises are for nobody, so the journey test picks a friend it made.
        private func showSampleRepeats() {
            let tomorrow = LocalDay.adding(1, to: today())
            let card = { (kind: ProposedCard.Kind, what: String, time: String?, pick: RepeatPick?) in
                let day = pick?.first(from: tomorrow) ?? tomorrow
                return ProposedCard(
                    kind: kind, what: what, details: "", day: day, time: time, countsAs: "meet_up", friendIds: [],
                    unknownNames: [], pings: kind == .reminder ? [.init(day: day, time: "09:00")] : [],
                    needed: pick == nil ? ["repeats"] : [], repeats: pick.map { .init(pick: $0) })
            }
            let said = [
                (
                    "Gym with June every Tuesday at 6",
                    card(.promise, "Gym with June", "18:00", .init(every: .week, weekdays: [2]))
                ),
                (
                    "Remind me to take my vitamins every day at 9",
                    card(.reminder, "Take vitamins", nil, .init(every: .day))
                ),
                ("Call June more often", card(.promise, "Call June", nil, nil)),
            ]
            items = said.flatMap { words, card in
                [
                    ChatItem(body: .you(text: words, answered: true, change: nil)),
                    ChatItem(body: .nudge(line: "Here's a plan.", fromAI: true, turn: "Here's a plan.")),
                    ChatItem(body: .card(card, saved: nil)),
                ]
            }
        }

        /// `-sample-who` too: "Who is Lily?" over a dinner with someone who isn't a friend yet, so the journey test can add
        /// them from the chat without the AI.
        private func showSampleWho() {
            items = [
                ChatItem(body: .you(text: "Dinner with Lily at Tartine tomorrow", answered: true, change: nil)),
                ChatItem(body: .nudge(line: "Who is Lily?", fromAI: true, turn: "Who is Lily?")),
                ChatItem(
                    body: .card(
                        ProposedCard(
                            kind: .promise, what: "Dinner with Lily at Tartine", details: "",
                            day: LocalDay.adding(1, to: today()), time: nil, countsAs: "meet_up", friendIds: [],
                            unknownNames: ["Lily"], pings: [], needed: []), saved: nil)),
            ]
        }

        /// `-sample-ideas` too: "3 ideas for Noah" under a message, so the journey test can pick one without the AI. Noah
        /// isn't one of the test account's friends, so the card names "a friend"; it's never saved.
        private func showSampleIdeas() {
            let idea = { (text: String, kind: String) in
                ProposedCard(
                    kind: .promise, what: text, details: "", day: nil, time: nil, countsAs: kind,
                    friendIds: ["sample-noah"],
                    unknownNames: [], pings: [], needed: ["day"])
            }
            items = [
                ChatItem(body: .you(text: "What can I do for Noah?", answered: true, change: nil)),
                ChatItem(
                    body: .ideas(
                        heading: "3 ideas for Noah",
                        ideas: [
                            idea("Get tacos with Noah", "meet_up"), idea("Call Noah on his walk home", "call"),
                            idea("Send Noah the road trip playlist", "text"),
                        ], picked: [], turn: "3 ideas for Noah")),
            ]
        }
    #endif

    // MARK: Undo

    /// Undo on a change line: the card goes back to how it was before that message, while it isn't saved yet.
    func undo(_ you: UUID) {
        guard let index = items.firstIndex(where: { $0.id == you }),
            case .you(let text, let answered, var change?) = items[index].body, !change.undone,
            let card = items.firstIndex(where: { $0.id == change.cardId }),
            case .card(let now, nil) = items[card].body
        else { return }
        // A later message, or a change by hand, changed it again: undoing this one would drop that change unseen.
        // Not now isn't a change to the card's parts: Undo looks past it, and keeps it (from /code-review).
        var asLeft = now
        asLeft.notNow = change.after.notNow
        guard asLeft == change.after else {
            return say(change.byHand == true ? ChatWords.changedByHand : ChatWords.changedSince)
        }
        var back = change.before
        back.notNow = now.notNow
        items[card].body = .card(back, saved: nil)
        items[card].actionId = change.beforeActionId
        // Which answer filled it in is no longer known: its save logs nothing.
        items[card].proposed = nil
        light(change.cardId, parts(changedFrom: now, to: change.before))
        change.undone = true
        items[index].body = .you(text: text, answered: answered, change: change)
        keep()
    }

    func parts(changedFrom before: ProposedCard, to after: ProposedCard) -> Set<ChatPromisePart> {
        var parts: Set<ChatPromisePart> = []
        if before.what != after.what { parts.insert(.what) }
        if before.details != after.details { parts.insert(.details) }
        if before.friendIds != after.friendIds || before.unknownNames != after.unknownNames { parts.insert(.friends) }
        if before.day != after.day { parts.insert(.day) }
        if before.when != after.when { parts.insert(.time) }
        if !before.repeatsAs(after) { parts.insert(.repeats) }
        if before.countsAs != after.countsAs { parts.insert(.countsAs) }
        if before.pings != after.pings { parts.insert(.reminder) }
        return parts
    }

    /// Field names once each, in the server's order.
    nonisolated static func ordered(_ fields: [String]) -> [String] {
        ["what", "details", "line", "day", "time", "happensOn", "repeat", "friends", "countsAs", "pings"]
            .filter(fields.contains)
    }

    /// The fields changed by hand since Nudge filled the card in, as the server names them (`edited`).
    nonisolated static func edited(from proposed: ProposedCard, to saved: ProposedCard) -> [String] {
        var fields: [String] = []
        if proposed.what != saved.what { fields.append(saved.kind == .note ? "line" : "what") }
        if proposed.details != saved.details { fields.append("details") }
        if proposed.friendIds != saved.friendIds || proposed.unknownNames != saved.unknownNames {
            fields.append("friends")
        }
        if proposed.day != saved.day { fields.append(saved.kind == .reminder ? "happensOn" : "day") }
        if proposed.when != saved.when { fields.append("time") }
        if !proposed.repeatsAs(saved) { fields.append("repeat") }
        if proposed.countsAs != saved.countsAs { fields.append("countsAs") }
        if proposed.pings != saved.pings { fields.append("pings") }
        return fields
    }

    /// Lights what changed, and puts it out a moment later. Why the card's last save didn't go through goes too: it was
    /// about the card as it was.
    func light(_ card: UUID, _ parts: Set<ChatPromisePart>) {
        problems[card] = nil
        lit[card] = parts
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            if self?.lit[card] == parts { self?.lit[card] = nil }
        }
    }
}
