import Foundation
import NudgeUI
import OpenAPIRuntime

/// Today and the next 6 days from GET /v1/today (specs/004-today), all in one answer so moving between days needs no
/// request: each day's open bubbles in the server's order, what was done today, and the strip's faces and counts. The
/// phone never sorts or words a bubble: the server does both (spec section 5, "The backend owns every rule").
struct TodayBoard: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let id: String
        let kind: Bubble.Kind
        /// The small line on top, as the server wrote it ("Promise · 6 PM").
        let label: String
        var title: String
        /// The line under the title ("This, or any catch-up by Fri").
        let line: String?
        var stars: Int
        /// What doing it counts as (Text, Call…).
        var countsAs: CountsAs?
        /// Who it's for, in the promise's order, shown in its chip.
        /// Only those still on it: not Sam once he cancelled.
        let friends: [Friend]
        /// Everything its card shows, for a promise; nil for a nudge.
        let promise: PromiseItem?
        /// What a nudge's sheet shows and allows (specs/006-nudges, "A bubble reads"); nil for a promise.
        var nudge: Nudge? = nil
        /// The friends whose rhythm doing it renews ("↻ Renews rhythm"); none for most.
        var renewsRhythmFor: [String] = []
        var renewsRhythm: Bool { !renewsRhythmFor.isEmpty }
        /// The server's one-line line ("Text Jane"), for a nudge's answering card; nil once its words change here.
        var shortSentence: String? = nil
        /// Days past its day, or past the friend's due day, while it's still open; nil when it isn't late.
        var daysLate: Int? = nil
        /// The first day a late promise can still be done on; nil when it isn't late, and for a nudge.
        var doneFrom: String? = nil
    }

    /// What you promised a friend, still open on Today; 0 days late when it's for today.
    struct OpenPromise: Equatable, Sendable {
        let countsAs: CountsAs
        let daysLate: Int
    }

    /// Each friend's open promise on Today, by friend: the longest late, or else today's first.
    var openPromises: [String: OpenPromise] {
        var found: [String: OpenPromise] = [:]
        for item in days.first?.open ?? [] {
            guard let promise = item.promise else { continue }
            let late = item.daysLate ?? 0
            for friend in promise.openFriends where late > found[friend.id]?.daysLate ?? -1 {
                found[friend.id] = OpenPromise(countsAs: promise.countsAs, daysLate: late)
            }
        }
        return found
    }

    /// A nudge's own fields, for its details sheet.
    struct Nudge: Equatable, Sendable {
        let details: String
        /// The day it is on ("2026-12-19"); nil for none yet.
        let day: String?
        /// The words are yours: you edited them, so the done answer asks "Still want to do this?".
        let yours: Bool
        /// Rerolls left on a rhythm nudge (3 to start); nil for any other.
        let rerollsLeft: Int?
    }

    /// A friend on a bubble.
    struct Friend: Equatable, Sendable {
        let id: String
        /// "Sam", or "Sam K." when two friends are called Sam: the chip's words.
        let shortName: String
        /// Their iPhone contact, for the chip's photo; nil when they have none (initials show).
        let contactId: String?
    }

    struct Day: Equatable, Sendable {
        /// A friend on that day, with how many bubbles they have.
        struct Face: Equatable, Sendable {
            let friendID: String
            /// For the initials in the strip's photo circle when there's no contact photo.
            let name: String
            /// Their iPhone contact, for the photo circle; nil when they have none.
            let contactId: String?
            let count: Int
        }

        /// YYYY-MM-DD, your local date.
        let date: String
        /// "Wed".
        let name: String
        /// The day's open bubbles, in order.
        let open: [Item]
        /// Everyone on that day once, first on the board first.
        let faces: [Face]
        let done: Int
        let total: Int

        /// How many of the day's open bubbles are for `friendID`: 0 once everything for them is answered. Nudge's own
        /// is optional, so it's left out while something else is on the day, as it is from `total`.
        func left(for friendID: String) -> Int { waiting(on: friendID, counted: total > 0) }

        /// The faces on today's card: not someone who has only Nudge's optional bubble, unless that's all there is.
        var countedFaces: [Face] {
            faces.filter { face in
                total == 0 || waiting(on: face.friendID, counted: true) > 0
                    || waiting(on: face.friendID, counted: false) < face.count
            }
        }

        /// Nothing open has to be done: only Nudge's optional ones may be left.
        var finished: Bool { !open.contains(where: \.counts) }

        private func waiting(on friendID: String, counted: Bool) -> Int {
            open.filter { (!counted || $0.counts) && $0.friends.contains { $0.id == friendID } }.count
        }
    }

    /// With no friends Today asks who you want to keep up with; with some and nothing on the board, it's a quiet day.
    let hasFriends: Bool

    /// The empty Today ("Add a friend"): no friends, so nothing on any day either.
    var asksForAFriend: Bool { !hasFriends }
    /// Today first, then the next 6 days.
    var days: [Day]
    /// You're at today's limit of calls to Nudge's AI: the dice say "More ideas at 3 AM" before you tap.
    var rerollsPaused = false
    /// All your stars, and this week's (Monday 3 AM to Monday 3 AM), for the stars chip; nil from a server that doesn't
    /// send them yet.
    var stars: Stars? = nil
    /// The flame's days (specs/008-stars-streak, "The API"); 0 from a server that doesn't send it yet.
    var streak = 0
    /// How the flame is doing; nil with nobody to keep up with, and from a server that doesn't send it yet.
    var flame: Flame? = nil
    /// The days letting go of a promise would put out: none once the flame is out.
    var flameToLose: Int { flame?.state == .out ? 0 : streak }

    /// Calling this promise off on its day, or late, puts out the flame: there is one, and a friend it makes late.
    func flameAtStake(_ promise: PromiseItem) -> Bool { flameToLose > 0 && !promise.openFriends.isEmpty }
    /// The open promise with this id, on any of its days.
    func promise(_ id: String) -> PromiseItem? {
        days.lazy.compactMap { $0.open.first { $0.id == id }?.promise }.first
    }

    /// Today's reminders tray, soonest first (specs/012-reminders): never on the board or in its counts. Empty from a
    /// server that doesn't send it yet.
    var reminders: [ReminderItem] = []

    struct Stars: Equatable, Sendable {
        let total: Int
        let week: Int
        /// The most stars a week pays; nil from a server that doesn't send it yet.
        let weekLimit: Int?
    }

    /// Every contact on the board once, first seen first, to read their photos. Each day's faces include everyone on
    /// its bubbles.
    var contactIds: [String] {
        var seen = Set<String>()
        return days.flatMap { $0.faces.compactMap(\.contactId) }.filter { seen.insert($0).inserted }
    }

    enum Result: Equatable, Sendable {
        case loaded(TodayBoard)
        /// Offline, the server down, or an answer we can't use: Today says "Couldn't reach Nudge".
        case failed
    }

    static func load(from api: Client) async -> Result {
        guard let output = try? await api.getToday(), case .ok(let ok) = output, case .json(let body) = ok.body,
            !body.days.isEmpty
        else { return .failed }
        return .loaded(
            TodayBoard(
                hasFriends: body.hasFriends,
                days: body.days.map { day in
                    Day(
                        date: day.date, name: day.name,
                        open: day.bubbles.filter { $0.state == .open }.map { bubble in
                            Item(
                                id: bubble.id,
                                kind: bubble.birthdayToday == true
                                    ? .birthdayToday : kind(bubble.kind, bubble.nudgeType),
                                label: bubble.label,
                                // Back today because a promise stopped covering it: "Back: dinner moved to Sat".
                                title: bubble.text, line: bubble.backLine ?? bubble.line, stars: bubble.stars,
                                countsAs: CountsAs(rawValue: bubble.countsAs.rawValue),
                                friends: bubble.friends.filter { $0.state == .open }.map {
                                    Friend(id: $0.id, shortName: $0.shortName, contactId: $0.contactId)
                                },
                                promise: asTodayReads(
                                    PromiseItem(
                                        id: bubble.id, isPromise: bubble.kind == .promise, text: bubble.text,
                                        details: bubble.details, countsAs: bubble.countsAs.rawValue, day: bubble.day,
                                        time: bubble.time, place: bubble.place, keptYourWord: bubble.keptYourWord,
                                        state: bubble.state.rawValue,
                                        friends: bubble.friends.map {
                                            PromiseItem.Friend(
                                                id: $0.id, shortName: $0.shortName, contactId: $0.contactId,
                                                state: $0.state.rawValue, rhythmDueOn: $0.rhythmDueOn)
                                        }, firstDay: bubble.firstDay, bonusStars: bubble.bonusStars,
                                        shortSentence: bubble.shortSentence), bubble),
                                nudge: bubble.kind == .nudge ? nudge(bubble) : nil,
                                renewsRhythmFor: bubble.renewsRhythmFor?.map(\.friendId) ?? [],
                                shortSentence: bubble.shortSentence, daysLate: bubble.daysLate,
                                doneFrom: bubble.doneFrom)
                        },
                        faces: day.friends.map {
                            Day.Face(friendID: $0.id, name: $0.name, contactId: $0.contactId, count: $0.count)
                        },
                        done: day.done,
                        total: day.total)
                },
                rerollsPaused: body.rerollsPaused,
                stars: body.stars.map { Stars(total: $0.total, week: $0.week, weekLimit: $0.weekLimit) },
                streak: body.streak?.days ?? 0, flame: body.streak.flatMap { flame($0, hasFriends: body.hasFriends) },
                reminders: (body.reminders ?? []).map {
                    ReminderItem(
                        id: $0.id, friendId: $0.friendId, what: $0.what, details: $0.details, happensOn: $0.happensOn,
                        day: $0.day, pings: $0.pings.map { .init(day: $0.day, time: $0.time, sent: $0.sent) },
                        daysLate: $0.daysLate, done: $0.done, repeats: $0._repeat?.value1.words,
                        regularId: $0._repeat?.value1.regularId)
                }))
    }

    /// Today as this phone last read it, from `today` on, and the day it was read; nil with nothing saved
    /// (specs/020-offline, "Opening"). It has no days once they're all over.
    static func saved(_ api: Client, from today: String) async -> (board: TodayBoard, readOn: String)? {
        await SavedCopy.$reading.withValue(true) {
            guard case .loaded(var board) = await load(from: api), let readOn = board.days.first?.date else {
                return nil
            }
            // The flame rolls up on the server's answer.
            board.flame?.wentUp = nil
            guard readOn < today else { return (board, readOn) }
            board.days.removeAll { $0.date < today }
            // What was left from a day that's over waits for the server.
            let ahead = try? await api.getToday().ok.body.json.days.first { $0.date == today }?.reminders
            board.reminders =
                (ahead ?? []).map(ReminderCalls.item) + board.reminders.filter { $0.day == nil && !$0.done }
            if let stars = board.stars, isNewWeek(today, since: readOn) {
                board.stars = Stars(total: stars.total, week: 0, weekLimit: stars.weekLimit)
            }
            return (board, readOn)
        }
    }

    /// A Monday has come since `readOn`, so this week's stars start again.
    static func isNewWeek(_ today: String, since readOn: String) -> Bool {
        guard let today = CalendarDay(today), let readOn = CalendarDay(readOn) else { return false }
        return readOn < today.monday
    }

    private static func flame(
        _ streak: Operations.getToday.Output.Ok.Body.jsonPayload.streakPayload, hasFriends: Bool
    ) -> Flame? {
        let state: FlameState
        switch streak.flame {
        case .going: state = .going
        case .paused: state = .paused
        case .out: state = .out
        case .some(.none), nil: return nil
        }
        // The server pauses it with nobody late on the day you saved it, when no friend has a rhythm, and with no friends.
        let noRhythms =
            state == .paused && (streak.late ?? []).isEmpty && streak.save?.savedToday != true && hasFriends
        return Flame(
            state: state, late: (streak.late ?? []).map { .init(friendId: $0.friendId, daysLate: $0.daysLate) },
            wentUp: streak.wentUp.map { .init(from: $0.from, to: $0.to, milestone: $0.milestone) },
            outOn: streak.outOn, gotTo: streak.gotTo,
            save: streak.save.map { .init(open: $0.open, savedToday: $0.savedToday, nextOn: $0.nextOn) },
            noRhythms: noRhythms)
    }

    private typealias Payload = Operations.getToday.Output.Ok.Body.jsonPayload.daysPayloadPayload.bubblesPayloadPayload

    private static func asTodayReads(_ promise: PromiseItem?, _ bubble: Payload) -> PromiseItem? {
        guard var promise else { return nil }
        promise.reminder = bubble.reminder.map { ReminderCalls.item($0.value1) }
        promise.sentence = bubble.sentence
        promise.repeats = bubble._repeat.map { PromiseItem.Repeats($0.value1) }
        promise.partOfDay = bubble.partOfDay.flatMap { DayPart(rawValue: $0.rawValue) }
        return promise
    }

    private static func nudge(_ bubble: Payload) -> Nudge {
        Nudge(
            details: bubble.details, day: bubble.day, yours: bubble.writtenBy == .you, rerollsLeft: bubble.rerollsLeft)
    }

    /// The stamp on the rim: a promise, or which kind of nudge.
    private static func kind(_ kind: Payload.kindPayload, _ nudgeType: Payload.nudgeTypePayload?) -> Bubble.Kind {
        switch (kind, nudgeType) {
        case (.promise, _): .promise
        case (.nudge, .birthday): .birthday
        case (.nudge, .rhythm): .rhythm
        case (.nudge, .just_in_time), (.nudge, nil): .justInTime
        // "We caught up" is made already done, so it's never among the open bubbles this maps.
        case (.caught_up, _): .promise
        }
    }
}

extension TodayBoard.Item {
    /// What answering it needs (Did it, Skip): a promise's own card, or for a nudge the same fields, as if
    /// it were a promise on `day` with everyone on it still to do it.
    func answering(on day: String) -> PromiseItem? {
        if let promise { return promise }
        // A promise still being made has no card yet: nothing to answer.
        guard kind != .promise, let countsAs else { return nil }
        return PromiseItem(
            id: id, text: title, details: "", countsAs: countsAs, day: day, time: nil, place: nil, keptYourWord: false,
            state: "open",
            friends: friends.map {
                PromiseItem.Friend(id: $0.id, shortName: $0.shortName, contactId: $0.contactId, state: "open")
            }, shortSentence: shortSentence)
    }
}

extension TodayBoard.Item {
    /// What doing it counts as, to edit on a card or a nudge's sheet: Meet up, a new promise's kind, when this build
    /// doesn't know the server's word.
    var editableCountsAs: CountsAs { countsAs ?? .meetUp }
}
