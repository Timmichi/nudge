import Foundation
import NudgeUI

/// A card Nudge proposed in the chat, as the phone keeps it (spec 010, "The AI calls"): a promise, a reminder or a note
/// line, in the API's words. Nothing is saved until its button is tapped.
struct ProposedCard: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case promise, reminder, note }

    struct Ping: Codable, Equatable, Sendable {
        /// "2026-12-18"
        let day: String
        /// "18:00"
        let time: String
    }

    var kind: Kind
    /// A promise's or reminder's words, or a note's line.
    var what: String
    var details: String
    /// A promise's day, or the day a reminder's thing happens ("2026-12-18"); nil when none.
    var day: String?
    /// A promise's time ("19:00"); nil for none. Setting one takes the part of the day off.
    var time: String? { didSet { if time != nil { partOfDay = nil } } }
    /// The part of its day you picked by hand instead of a time. Nudge itself never fills it in. Optional, so chats kept
    /// before it still load.
    var partOfDay: DayPart? = nil { didSet { if partOfDay != nil { time = nil } } }
    /// A promise's kind, as the API words it ("meet_up").
    var countsAs: String
    var friendIds: [String]
    /// Names that aren't exactly one of your friends: "Who is Lily?".
    var unknownNames: [String]
    var pings: [Ping]
    /// What Nudge couldn't tell ("what", "day", "friends", "pings", "repeats"): the card waits for it.
    var needed: [String]
    /// Nudge offered it while talking (talk first): its buttons are Promise it and a quiet Not now. Optional, so chats
    /// kept before it still load.
    var offered: Bool? = nil
    /// Not now was tapped on the offer: "Not saved", with the save as a link, and Nudge is told not to offer it again.
    var notNow: Bool? = nil
    /// Your words for a promise's day or time that is still Nudge's guess ("this weekend", "after 7"; spec 010, "A
    /// guessed day or time"): shown with a "?" until you pick it or tap ✓ on it. Optional, so chats kept before it
    /// still load.
    struct Guessed: Codable, Equatable, Sendable {
        var day: String?
        var time: String?
    }
    var guessed: Guessed? = nil
    /// How a promise or a reminder repeats (specs/016-repeats, rule 10): its row shows while this is here. `pick` is nil
    /// for Never, once that's picked by hand. Optional, so chats kept before it still load.
    struct Repeats: Codable, Equatable, Sendable {
        var pick: RepeatPick?
    }
    var repeats: Repeats? = nil
    /// The pings a saved promise got, its own or the usual ones, so its row stays true once they've passed. Optional, so
    /// chats kept before it still load.
    var savedPings: [Ping]? = nil
    /// In an answer only: the open card this one replaces, as the app sent it (its chat item's id). Never kept.
    var ref: String? = nil
    /// The id its save sends (a promise's id, or an action id). New whenever the card changes, so a save that got no
    /// answer for the old fields is never taken as the new fields saved (from /code-review).
    var saveId = UUID().uuidString

    /// The parts shown with a "?".
    var guessedParts: Set<ChatPromisePart> {
        var parts: Set<ChatPromisePart> = []
        if guessed?.day != nil { parts.insert(.day) }
        if guessed?.time != nil { parts.insert(.time) }
        return parts
    }

    /// The day or time picked, or kept with ✓: it's yours now, and its "?" goes.
    mutating func makeYours(_ part: ChatPromisePart) {
        if part == .day { guessed?.day = nil }
        if part == .time { guessed?.time = nil }
        if guessed?.day == nil && guessed?.time == nil { guessed = nil }
    }

    /// When on its day: "7 PM", "Evening"; nil for any time.
    var when: String? { time.map(PromiseItem.clock) ?? partOfDay?.title }

    /// Nudge can't tell how often: its row asks.
    var needsRepeat: Bool { needed.contains("repeats") }

    /// The Repeats row: "Every Tue", "Never", or what Nudge asks; nil for no row.
    var repeatsRow: String? { needsRepeat ? "Repeats?" : repeats.map { $0.pick?.words ?? "Never" } }

    /// Whether both repeat the same way: a card with no row and one set to Never do.
    func repeatsAs(_ other: ProposedCard) -> Bool {
        needsRepeat == other.needsRepeat && repeats?.pick == other.repeats?.pick
    }

    /// Counts as on a promise's card, and the icon on an idea's line.
    var kindOfPromise: CountsAs { CountsAs(rawValue: countsAs) ?? .meetUp }

    /// Who it's for is still to be said: Nudge asked, a name isn't one of your friends, or it's a promise with nobody on
    /// it, which can't be saved (Tim, 2026-12-22).
    var needsFriend: Bool {
        needed.contains("friends") || !unknownNames.isEmpty || (kind == .promise && friendIds.isEmpty)
    }

    /// The card can be saved: nothing needed, a promise has a friend and its day, and a reminder a day or a ping (with a
    /// day alone it waits in the tray, spec 012).
    var ready: Bool {
        guard needed.isEmpty, !needsFriend, !what.isEmpty else { return false }
        switch kind {
        case .promise: return day != nil
        case .reminder: return day != nil || !pings.isEmpty
        case .note: return true
        }
    }

    /// The same card from a message: the one a change in place replaces. Same kind and the same words, with a friend
    /// in common or nobody on either ("make it Sunday" and "add Sam" keep "Dinner with Noah"). New words are a new card
    /// ("also coffee with Noah"): an extra card is easy to leave, a lost one isn't (from the Claude review).
    func isSameThing(as other: ProposedCard) -> Bool {
        guard kind == other.kind, what.lowercased() == other.what.lowercased() else { return false }
        if friendIds.isEmpty && other.friendIds.isEmpty { return true }
        return !Set(friendIds).isDisjoint(with: other.friendIds)
    }
}

/// One thing in the chat, kept on the phone until Clear chat (spec 010, "History").
struct ChatItem: Codable, Equatable, Identifiable, Sendable {
    /// What a message changed on a card already in the chat, so Undo can put it back.
    struct Change: Codable, Equatable, Sendable {
        let words: String
        let cardId: UUID
        let before: ProposedCard
        /// The card as this message left it: Undo only puts it back while it's still so.
        let after: ProposedCard
        /// The card's `actionId` before this message, which Undo puts back with the card, for Report.
        var beforeActionId: String?
        var undone = false
        /// The card was changed by hand since: Undo says so instead. Optional, so chats kept before it still load.
        var byHand: Bool?
    }

    enum Body: Codable, Equatable, Sendable {
        /// What you sent. `answered`: Nudge answered it, so it goes back as context, as `unreached`
        /// words do; anything it refused never does.
        case you(text: String, answered: Bool, change: Change?)
        /// Nudge's line. `turn`: the line and its cards as the next message sends them back; nil for the app's own
        /// fixed lines, which never go back.
        case nudge(line: String, fromAI: Bool, turn: String?)
        /// A card, and once saved the one line it becomes ("Promised · Dinner with Noah · Fri 7 PM").
        case card(ProposedCard, saved: String?)
        /// Suggestion chips (a new chat, or under the off-topic line).
        case suggestions([String])
        /// Feedback about the app Nudge offers to send (spec 010, item 10): your words, editable, until you send it.
        case feedback(words: String, sent: Bool)
        /// Nudge's ideas: lines under their heading, never cards (spec 010, item 7). `picked`: the ones tapped, each of
        /// which made its card. `turn`: the heading and the ideas as the next message sends them back.
        case ideas(heading: String, ideas: [ProposedCard], picked: [Int], turn: String)
        /// The chips under "Who's it for?": these friends, then Just me.
        case who(friendIds: [String])
        /// Where a Nudge day starts (YYYY-MM-DD), before its first message: a divider (spec 010, "History").
        case day(String)
    }

    /// A card as Nudge filled it in: the message's id and the card's place in that answer, so a save can say which
    /// fields you changed first (POST /v1/agent/saved; spec 010, `ai_calls.saved_cards`).
    struct Proposed: Codable, Equatable, Sendable {
        let actionId: String
        let place: Int
        let card: ProposedCard
        /// Fields you changed by hand before a later message changed the card: they went back to Nudge and came back
        /// on its new card, and are still yours (from /code-review).
        var byHand: [String] = []
    }

    var id = UUID()
    /// For Nudge's own lines and cards, the message they answered (or last changed them): the id the server logged the
    /// AI call by, so a Report can be found. Nil for your words and the app's fixed lines.
    var actionId: String?
    var body: Body
    /// A card from Nudge's answer, as it came; nil for a card from a tapped idea, one put back by Undo, and chats kept
    /// before it.
    var proposed: Proposed? = nil
    /// On Nudge's talk reply, the days (YYYY-MM-DD) of the saved notes its words used. Optional, so chats kept before it
    /// still load.
    var notes: [String]?
    /// On Nudge's reply, what the server says it looked at for it. Optional, so chats kept before it still load.
    var looked: [ChatCalls.Looked]?
    /// On your words, the friends you picked in them with @, so Retry sends them again. Optional, so chats kept before it
    /// still load.
    var picks: [MentionedText.Mark]?
    /// Nudge's reply is a talk reply: Copy and Retry go under it. Optional, so chats kept before it still load.
    var talk: Bool?
    /// On your words, that Nudge couldn't be reached and you wrote something new instead of trying again: they go back
    /// with the next message. Optional, so chats kept before it still load.
    var unreached: Bool?
}

/// The chat's words that aren't the model's (spec 010, "Fixed words"), and how the app words a change.
enum ChatWords {
    static let offTopic = "I can only talk about your friends and plans."
    static let cannotHelp = "I can't help with that one. You can still make it by hand on Today."
    /// Words Nudge can't read ("J", "Hhjk"; Tim's answer 10, 2026-12-17).
    static let unclear = "I didn't catch that. Try something like \u{201C}Dinner with Noah Friday at 7\u{201D}."
    static let paused =
        "Nudge is taking a break until 3 AM. You can still make things by hand on Today."
    static let needsYourOK = "Nudge needs your OK before it reads messages. Your words are still here."
    static let cantAnswerNow =
        "Nudge can't answer right now. Your words are still here. Try again later, or make it by hand."
    static let answerFirst = "Tap Allow or Not now first. Your words are still here."
    static let notReached = "Couldn't reach Nudge"
    static let unreachable = notReached + " · Try again"
    static let tooMany = "That's 5 messages in a minute. Wait a minute, then send it again."
    static let couldntSave = "Couldn't save · Try again"
    /// Promise it on a promise this chat already saved: no second copy by accident, so breaking one never breaks two.
    static let alreadyPromised = "You already promised this. To make another, tap Promise it again."
    /// The server's 409 `in_recently_deleted` for a note line: trying again fails the same way until the page is back.
    static let todaysPageDeleted = "Today's note is in Recently deleted · Restore it to add to it"
    static let changedSince = "That card changed again since. Undo its newest change first."
    static let changedByHand = "You changed that card since. Change it on the card."
    /// The one offer after Nudge's line when its card has no time (spec 010, "Helpful, not wordy").
    static let addATime = "Add a time?"
    /// Ideas for nobody named (spec 010, item 7): the chips under it answer.
    static let whoFor = "Who's it for?"
    /// A tapped idea's card comes under this, with the day still to pick.
    static let plan = "Here's a plan."
    static let whichDay = "Which day works?"

    /// A tapped idea as Nudge reads it back: 'picked: "Get tacos"', which the server looks past (never a line Nudge
    /// writes), so a quick reply under those ideas is still about them; then its card.
    static func pickedTurn(_ card: ProposedCard, name: (String) -> String) -> String {
        "picked: \"\(card.what)\"\n" + turn(card, name: name)
    }

    /// An idea as Nudge reads it back in the next message's turns: "Only texts" knows who the ideas were for.
    static func ideaTurn(_ idea: ProposedCard, name: (String) -> String) -> String {
        let people = idea.friendIds.map(name)
        let with = people.isEmpty ? "" : ", with \(PromiseItem.joined(people))"
        return "idea: \"\(idea.what)\"\(with), counts as \(idea.countsAs)"
    }

    /// The three a new chat offers, different each time, with your friends' names where it can (spec 010, item 11).
    static func suggestions(friends: [String]) -> [String] { Array(examples(friends: friends).prefix(3)) }

    /// Things you could say, for the chat's empty box.
    static func examples(friends: [String]) -> [String] {
        var names = friends.shuffled()
        let first = names.popLast() ?? "Noah"
        let second = names.popLast() ?? "Mom"
        let third = names.popLast() ?? "Sam"
        let all = [
            "Dinner with \(first) Friday at 7", "Remind me to call \(second) Sunday", "Ideas for \(third)",
            "Coffee with \(second) next week", "Remind me about \(first)'s birthday", "\(third) got the job",
        ]
        return all.shuffled()
    }

    /// What a change did to a card, said in a few words: "Moved to Sun", "Added Sam", "Time 8 AM". Two at most, then
    /// "and more".
    static func change(from before: ProposedCard, to after: ProposedCard, today: String, name: (String) -> String)
        -> String
    {
        var parts: [String] = []
        if before.day != after.day, let day = after.day { parts.append("Moved to \(dayWords(day, today: today))") }
        if before.when != after.when { parts.append(after.when.map { "Time \($0)" } ?? "No time") }
        if !before.repeatsAs(after) {
            parts.append(after.needsRepeat ? "Repeats?" : now(after.repeats?.pick))
        }
        let added = after.friendIds.filter { !before.friendIds.contains($0) }.map(name)
        let removed = before.friendIds.filter { !after.friendIds.contains($0) }.map(name)
        if !added.isEmpty { parts.append("Added \(PromiseItem.joined(added))") }
        if !removed.isEmpty { parts.append("Took off \(PromiseItem.joined(removed))") }
        if before.countsAs != after.countsAs && after.kind == .promise {
            parts.append("Now a \(after.kindOfPromise.title.lowercased())")
        }
        // A reminder that only moved with its card's day gets no words of its own.
        let sameDay = before.day == after.day
        if before.pings.map(\.time) != after.pings.map(\.time) || (sameDay && before.pings != after.pings) {
            if let ping = after.pings.first {
                let newDay = sameDay && before.pings.first?.day != ping.day
                let on = newDay ? "\(dayWords(ping.day, today: today)) " : ""
                parts.append("Reminder \(on)\(PromiseItem.clock(ping.time))")
            } else if after.kind == .promise {
                parts.append(after.when == nil ? "No reminder" : "Usual reminder")
            }
        }
        if before.what != after.what { parts.append("New words") }
        if before.details != after.details { parts.append("New details") }
        if parts.isEmpty { return "No change" }
        return parts.count > 2 ? parts.prefix(2).joined(separator: ", ") + " and more" : parts.joined(separator: ", ")
    }

    /// "Now every Tue", "Now Mon, Wed, Fri", or "Doesn't repeat now".
    private static func now(_ pick: RepeatPick?) -> String {
        guard let words = pick?.words else { return "Doesn't repeat now" }
        return "Now "
            + words.replacing("Every", with: "every").replacing("Weekdays", with: "weekdays")
    }

    /// "Today", "Sat 28" within the next week, "Sat, Dec 19" after, as the promise card words a day.
    static func dayWords(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        if day > today, day <= LocalDay.adding(6, to: today) {
            return LocalDay.words(day, .dateTime.weekday(.abbreviated).day())
        }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// The days of the notes Nudge's words on this line used, as its chips: "Mon, Dec 14" (talk first).
    static func noteDays(_ item: ChatItem) -> [String] {
        (item.notes ?? []).map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    }

    /// A card as Nudge reads it back in the next message's turns, so "make it Sunday" knows what "it" is.
    static func turn(_ card: ProposedCard, name: (String) -> String) -> String {
        var words = "\(card.kind.rawValue): \"\(card.what)\""
        let people = card.friendIds.map(name) + card.unknownNames
        if !people.isEmpty { words += ", with \(PromiseItem.joined(people))" }
        if let day = card.day { words += card.kind == .reminder ? ", happens \(day)" : ", on \(day)" }
        if let time = card.time { words += " at \(time)" }
        if let pick = card.repeats?.pick { words += ", repeats \(pick.words.lowercased())" }
        if card.kind == .promise { words += ", counts as \(card.countsAs)" }
        if !card.pings.isEmpty {
            words += ", pings " + card.pings.map { "\($0.day) \($0.time)" }.joined(separator: ", ")
        }
        if !card.details.isEmpty { words += ", details \"\(card.details)\"" }
        return words
    }
}

/// The Nudge day the chat belongs to: it starts fresh at 3 AM (spec 010, "One running chat").
enum ChatDay {
    static func of(_ now: Date, calendar: Calendar = .current) -> String {
        let shifted = calendar.date(byAdding: .hour, value: -3, to: now) ?? now
        let parts = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension StringProtocol {
    /// The longest start that's at most `units` UTF-16 units, never cutting a character in two.
    func prefix(utf16 units: Int) -> SubSequence {
        var used = 0
        var end = startIndex
        for index in indices {
            used += self[index].utf16.count
            if used > units { break }
            end = self.index(after: index)
        }
        return self[..<end]
    }
}

extension ChatItem {
    /// A day's divider.
    var isDay: Bool { if case .day = body { true } else { false } }

    /// Nudge's own reply to a message: the model's line, or its ideas.
    var isReply: Bool {
        switch body {
        case .nudge(_, true, _), .ideas: true
        default: false
        }
    }
}

extension ChatCalls.Answer {
    /// An answer of Nudge's own, which Retry puts in the old one's place; the app's own lines leave the old one.
    var isNew: Bool {
        switch self {
        case .cards, .talk, .ideas, .who, .feedback: true
        default: false
        }
    }

    /// Nudge read the message and wouldn't take it, so it never goes back with a later one.
    var isRefusal: Bool {
        switch self {
        case .offTopic, .cannotHelp, .unclear: true
        default: false
        }
    }
}

extension ChatWords {
    /// A card from a day before, as its one line: saved, its saved line's status, its words and when ("Promised",
    /// "Dinner with Priya", "Sat 26, 7 PM"); not saved, its kind and words ("Not saved", "Reminder · Get Priya a card").
    /// Its day is worded from `today`, as the line kept with it may say "Today" for a day that's gone.
    static func historyLine(_ card: ProposedCard, saved: String?, today: String) -> (
        status: String, words: String, when: String
    ) {
        if let saved {
            let status = saved.range(of: " · ").map { String(saved[..<$0.lowerBound]) } ?? saved
            guard card.kind == .promise else { return (status, card.what, "") }
            // No month, so the words keep the room.
            let day = card.day.map { $0 == today ? "Today" : LocalDay.words($0, .dateTime.weekday(.abbreviated).day()) }
            let when = [day, card.when].compactMap { $0 }.joined(separator: ", ")
            return (status, card.what, when)
        }
        let kind =
            switch card.kind {
            case .promise: "Promise"
            case .reminder: "Reminder"
            case .note: "Note"
            }
        return ("Not saved", "\(kind) · \(card.what)", "")
    }

    /// A divider's words: "Today", "Yesterday", then "Mon, Dec 21" (spec 010, "History"). `today` is the Nudge day.
    static func dayTitle(_ day: String, today: String) -> String {
        guard day != today else { return "Today" }
        // Both are calendar days, read and shown in UTC so no time zone moves them.
        let format = Date.ISO8601FormatStyle().year().month().day()
        guard let date = try? Date(day, strategy: format), let now = try? Date(today, strategy: format) else {
            return day
        }
        if now.timeIntervalSince(date) == 24 * 3600 { return "Yesterday" }
        return date.formatted(
            Date.FormatStyle(timeZone: .gmt).weekday(.abbreviated).month(.abbreviated).day())
    }
}
