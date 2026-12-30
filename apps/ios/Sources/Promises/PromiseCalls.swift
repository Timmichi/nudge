import Foundation
import NudgeUI
import OpenAPIRuntime

/// The answering calls (specs/005-promises, "The API"), each read into `Saving.Answer`: the server's answer, its
/// reason for saying no, or nothing (worth a retry). The ids sent make each one safe to repeat.
enum PromiseCalls {
    /// What keeping it earned, and the change Undo takes back.
    struct Kept: Sendable {
        let stars: Int
        let keptYourWord: Int
        /// Why nothing was added ("friend_today", "week_full"); nil when stars were added.
        var noneBecause: String? = nil
        /// This one reached the week's 800: its pill says so, and "Full week ★" plays.
        var weekFull = false
        /// All your stars now.
        let starTotal: Int
        let changeId: String
        /// The rhythms this catch-up renewed (specs/006-nudges flow 5), for the line after the done pill.
        var renewed: [Renewed] = []
        /// A rhythm nudge in your own words that floated off, for "Still want to do this?".
        var stillWant: StillWant? = nil
        /// What the flame went up to, from an earlier day logged now; nil when it didn't move.
        var flame: Int? = nil
    }

    /// "Caught up with Noah · next due Dec 16": who, and their next due day ("YYYY-MM-DD").
    struct Renewed: Equatable, Sendable {
        let friendId: String
        let name: String
        /// nil when the server doesn't know it yet.
        let nextDueOn: String?
    }

    /// What you wrote on a rhythm nudge another catch-up renewed, and whose it was.
    struct StillWant: Equatable, Sendable {
        let bubbleId: String
        /// nil in an answer saved before the server named the friend: then the app doesn't ask.
        let friendId: String?
        let text: String
    }

    /// The change Undo takes back, and whether to ask about stopping the repeat: the second date in a row called off.
    struct CalledOff: Sendable {
        let changeId: String
        let askToEnd: Bool
    }

    /// POST /bubbles/:id/done. `friendIds` only for some of its friends ("I went anyway" sends Sam's). `day` is an
    /// earlier one ("I did it earlier", on a late promise); nil is the day of `madeAt`, when you tapped.
    static func keep(
        _ api: Client, id: String, actionId: String, friendIds: [String]?, day: String? = nil, madeAt: Date
    ) async -> Saving.Answer<Kept> {
        do {
            switch try await api.keepBubble(
                path: .init(id: id),
                body: .json(.init(actionId: actionId, friendIds: friendIds, madeAt: madeAt, day: day)))
            {
            case .ok(let ok):
                let body = try ok.body.json
                return .saved(
                    Kept(
                        stars: body.stars.kind, keptYourWord: body.stars.keptYourWord,
                        noneBecause: body.stars.noneBecause?.rawValue, weekFull: body.stars.weekFull == true,
                        starTotal: body.starTotal,
                        changeId: body.changeId,
                        renewed: body.rhythmRenewed.map {
                            Renewed(friendId: $0.friendId, name: $0.shortName, nextDueOn: $0.nextDueOn)
                        },
                        stillWant: body.stillWant.map {
                            StillWant(bubbleId: $0.bubbleId, friendId: $0.friendId, text: $0.text)
                        }, flame: day == nil ? nil : body.streak?.wentUp?.to))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/call-off: free before its day; on its day only with `countsAsBroken` (the midnight guard).
    static func callOff(
        _ api: Client, id: String, actionId: String, onItsDay: Bool, madeAt: Date
    ) async -> Saving.Answer<CalledOff> {
        do {
            switch try await api.callOffPromise(
                path: .init(id: id),
                body: .json(.init(actionId: actionId, madeAt: madeAt, countsAsBroken: onItsDay ? true : nil)))
            {
            case .ok(let ok):
                let body = try ok.body.json
                return .saved(CalledOff(changeId: body.changeId, askToEnd: body.askToEnd == true))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/let-go: calling off a promise once its day has passed.
    static func letGo(_ api: Client, id: String, actionId: String, madeAt: Date) async -> Saving.Answer<CalledOff> {
        do {
            switch try await api.letGoPromise(
                path: .init(id: id), body: .json(.init(actionId: actionId, madeAt: madeAt)))
            {
            case .ok(let ok): return .saved(CalledOff(changeId: try ok.body.json.changeId, askToEnd: false))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// "Sam cancelled" once its day has passed is the check-in's answer (POST /check-in/answers), for 6 days.
    static func cancelledLate(
        _ api: Client, id: String, day: String, friendId: String, actionId: String
    ) async -> Saving.Answer<Saving.Saved> {
        do {
            let body = Operations.answerCheckIn.Input.Body.jsonPayload(
                actionId: actionId, bubbleId: id, friendId: friendId, day: day, answer: .cancelled)
            switch try await api.answerCheckIn(body: .json(body)) {
            case .ok: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/friend-cancelled, on its day: Sam's part costs nothing.
    static func friendCancelled(_ api: Client, id: String, friendId: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.friendCancelled(path: .init(id: id), body: .json(.init(friendId: friendId))) {
            case .ok: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/new-day: a new promise, with the app's id, that makes up for this one: only `friendIds`'
    /// parts, or every part that didn't happen when nil.
    static func newDay(
        _ api: Client, id: String, newId: String, day: String, friendIds: [String]? = nil, madeAt: Date? = nil
    ) async -> Saving.Answer<Saving.Saved> {
        do {
            let body = Operations.pickNewDay.Input.Body.jsonPayload(
                id: newId, day: day, friendIds: friendIds, madeAt: madeAt)
            switch try await api.pickNewDay(path: .init(id: id), body: .json(body)) {
            case .ok, .created: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/undo with the change's id.
    static func undo(_ api: Client, id: String, changeId: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.undoChange(path: .init(id: id), body: .json(.init(changeId: changeId))) {
            case .ok: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// The change, then the nudge it answered too. Undone already is answered as it is, so Try again can send both.
    static func undo(_ api: Client, id: String, _ change: TodayStore.Undo) async -> Saving.Answer<Saving.Saved> {
        let undone = await undo(api, id: id, changeId: change.changeId)
        guard case .saved = undone, let nudge = change.nudge else { return undone }
        return await undo(api, id: nudge.id, changeId: nudge.changeId)
    }

    /// POST /bubbles/:id/take-back: a promise just made goes, and the reminder it replaced comes back, together.
    static func takeBack(_ api: Client, id: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.takeBackPromise(path: .init(id: id)) {
            case .ok: return .saved(.init())
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// A promise as the card sends it.
    struct Fields: Equatable, Sendable {
        var text: String
        var details: String
        var countsAs: CountsAs
        var day: String
        /// "18:00", or nil for none. A time takes the place of a part of the day, and a part of a time.
        var time: String? { didSet { if time != nil { partOfDay = nil } } }
        var partOfDay: DayPart? { didSet { if partOfDay != nil { time = nil } } }
        /// Only kept for Help and Meet up; empty is none.
        var place: String
        var friendIds: [String]
        /// Remind me, held here only on a date of a promise that repeats: `changed` doesn't send it.
        var remind = RemindChange()

        /// The place to send: only for Help and Meet up, and only when there is one.
        var sentPlace: String? {
            let trimmed = place.trimmingCharacters(in: .whitespacesAndNewlines)
            return [.help, .meetUp].contains(countsAs) && !trimmed.isEmpty ? trimmed : nil
        }
    }

    /// POST /bubbles with the app's id, so a resend answers with the promise already made. Answers whether this call
    /// made it (201), or found it made by an earlier try (200), maybe with that try's fields.
    /// - Parameter reminder: its Remind me row as set on the card: nil leaves the server's default (a chat card
    ///   with no pings of its own), `.on` is on at the default pings, `.off` switches it off, `.pings` replaces the default.
    static func make(
        _ api: Client, id: String, _ fields: Fields, reminder: NewReminder? = nil, fromReminderId: String? = nil,
        madeAt: Date? = nil
    ) async -> Saving.Answer<Bool> {
        let details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
        // The API's kinds are the same seven words as CountsAs's.
        guard
            let kind = Operations.makePromise.Input.Body.jsonPayload.countsAsPayload(rawValue: fields.countsAs.rawValue)
        else { return .refused("bad_request") }
        do {
            switch try await api.makePromise(
                body: .json(
                    .init(
                        id: id, text: fields.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        details: details.isEmpty ? nil : details, countsAs: kind,
                        day: fields.day, time: fields.time,
                        partOfDay: fields.partOfDay.flatMap { .init(rawValue: $0.rawValue) },
                        place: fields.sentPlace, friendIds: fields.friendIds,
                        reminder: reminder.map(\.sent), fromReminderId: fromReminderId, madeAt: madeAt)))
            {
            case .created: return .saved(true)
            case .ok: return .saved(false)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// PATCH /bubbles/:id with only what changed from `before`; a new day goes with an action id, and answers the
    /// change Undo takes back (nil for an edit that isn't a move).
    static func change(
        _ api: Client, id: String, actionId: String, from before: Fields, to after: Fields, madeAt: Date? = nil
    ) async -> Saving.Answer<String?> {
        await changed(api, id: id, actionId: actionId, from: before, to: after, madeAt: madeAt).map(\.changeId)
    }

    /// `change`, answering the server's whole answer: the bubble as it now is, and the move's change id.
    static func changed(
        _ api: Client, id: String, actionId: String, from before: Fields, to after: Fields, madeAt: Date? = nil
    ) async -> Saving.Answer<Operations.changePromise.Output.Ok.Body.jsonPayload> {
        typealias Body = Operations.changePromise.Input.Body.jsonPayload
        var body = Body(madeAt: madeAt)
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if trim(after.text) != trim(before.text) { body.text = trim(after.text) }
        if trim(after.details) != trim(before.details) { body.details = trim(after.details) }
        if after.countsAs != before.countsAs {
            // The API's kinds are the same seven words as CountsAs's.
            guard let kind = Body.countsAsPayload(rawValue: after.countsAs.rawValue) else {
                return .refused("bad_request")
            }
            body.countsAs = kind
        }
        if after.day != before.day {
            body.day = after.day
            body.actionId = actionId
        }
        var remove: [Body.removePayloadPayload] = []
        if after.time != before.time {
            // A part of the day in its place takes it off by itself, and a time does that to a part.
            if let time = after.time { body.time = time } else if after.partOfDay == nil { remove.append(.time) }
        }
        if after.partOfDay != before.partOfDay {
            if let part = after.partOfDay {
                body.partOfDay = .init(rawValue: part.rawValue)
            } else if after.time == nil {
                remove.append(.partOfDay)
            }
        }
        if after.sentPlace != before.sentPlace {
            if let place = after.sentPlace { body.place = place } else { remove.append(.place) }
        }
        if !remove.isEmpty { body.remove = remove }
        if after.friendIds != before.friendIds { body.friendIds = after.friendIds }
        do {
            switch try await api.changePromise(path: .init(id: id), body: .json(body)) {
            case .ok(let ok): return .saved(try ok.body.json)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// DELETE /bubbles/:id: before its day, to Recently deleted for 30 days. Already deleted: the same answer.
    static func delete(_ api: Client, id: String, madeAt: Date? = nil) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.deletePromise(path: .init(id: id), query: .init(madeAt: madeAt)) {
            case .noContent: return .saved(.init())
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// What GET /coming-up says of the days after today.
    struct Plans: Sendable {
        /// Every promise, by day.
        var days: [String: [PromiseItem]] = [:]
        /// What repeats, by its id.
        var repeats: [String: RepeatDates] = [:]

        fileprivate mutating func add(
            _ items: [(
                promise: Components.Schemas.Bubble?, reminder: Components.Schemas.Reminder?,
                notMade: Components.Schemas.Regular?
            )], on day: String
        ) {
            let promises = items.compactMap { $0.promise.flatMap { PromiseItem($0) } }
            days[day, default: []] += promises
            // One moved by itself counts on the day it was made for, which is the day its repeat names.
            for promise in promises {
                if let id = promise.repeats?.regularId { repeats[id]?.days.append(promise.firstDay ?? promise.day) }
            }
            for reminder in items.compactMap(\.reminder) {
                if let id = reminder._repeat?.value1.regularId { repeats[id]?.days.append(day) }
            }
            for repeating in items.compactMap(\.notMade) { repeats[repeating.id]?.days.append(day) }
        }
    }

    /// A repeat's own time, how it comes back and from which day, and the days Coming up lists of it.
    struct RepeatDates: Equatable, Sendable {
        let time: String?
        let pick: RepeatPick
        let startsOn: String
        /// How many of its last dates were done; nil before its first.
        var recent: Recent?
        var days: [String] = []
        var partOfDay: DayPart? = nil

        struct Recent: Equatable, Sendable {
            let done: Int
            let of: Int
        }
    }

    /// Every promise after today from GET /coming-up, for the day picker, "Already on Tue" and a repeat's question.
    /// Empty when it can't be read: the picker then shows only what Today knows.
    static func comingUp(_ api: Client) async -> Plans {
        guard let body = try? await api.getComingUp().ok.body.json else { return Plans() }
        return plans(body)
    }

    static func plans(_ body: Operations.getComingUp.Output.Ok.Body.jsonPayload) -> Plans {
        var plans = Plans()
        for repeating in body.repeating ?? [] {
            plans.repeats[repeating.id] = RepeatDates(
                time: repeating.time, pick: .init(repeating._repeat), startsOn: repeating._repeat.startsOn,
                recent: repeating.recent.map { .init(done: $0.done, of: $0.of) },
                partOfDay: repeating.partOfDay.flatMap { DayPart(rawValue: $0.rawValue) })
        }
        // The next 14 days, then the months after them: the same items in two shapes. Types this build doesn't know
        // are skipped.
        for day in body.days {
            plans.add(day.items.map { ($0.promise?.value1, $0.reminder?.value1, $0._repeat?.value1) }, on: day.date)
        }
        for day in body.months.flatMap(\.days) {
            plans.add(day.items.map { ($0.promise?.value1, $0.reminder?.value1, $0._repeat?.value1) }, on: day.date)
        }
        return plans
    }
}

extension PromiseCalls.Fields {
    /// A promise's fields as they are, to change from.
    init(_ promise: PromiseItem) {
        self.init(
            text: promise.text, details: promise.details, countsAs: promise.countsAs, day: promise.day,
            time: promise.time, partOfDay: promise.partOfDay, place: promise.place ?? "",
            friendIds: promise.friends.map(\.id))
    }
}

extension PromiseItem {
    /// One made on this phone, before the server has answered for it.
    init(id: String, _ fields: PromiseCalls.Fields, friends: [Friend]) {
        self.init(
            id: id, text: fields.text, details: fields.details, countsAs: fields.countsAs, day: fields.day,
            time: fields.time, place: fields.sentPlace, keptYourWord: false, state: "open", friends: friends,
            firstDay: fields.day, partOfDay: fields.partOfDay)
    }

    /// As changed on its card, before the server has answered. `known`: everyone the card can name.
    func with(_ fields: PromiseCalls.Fields, known: [Friend]) -> PromiseItem {
        PromiseItem(
            id: id, text: fields.text, details: fields.details, countsAs: fields.countsAs, day: fields.day,
            time: fields.time, place: fields.sentPlace,
            keptYourWord: keptYourWord && firstDay.map { fields.day <= $0 } ?? false, state: state,
            friends: fields.friendIds.compactMap { id in (friends + known).first { $0.id == id } }, firstDay: firstDay,
            bonusStars: bonusStars,
            reminder: reminder.map { RemindChange().shown(on: $0, from: .init(self), to: fields) },
            partOfDay: fields.partOfDay)
    }
}

extension PromiseCalls.Fields {
    /// Whether a save of `other` would leave these fields as they are: words trimmed, a place only where it's
    /// kept, anyone's order.
    func sameAsSent(_ other: PromiseCalls.Fields) -> Bool {
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return trim(text) == trim(other.text) && trim(details) == trim(other.details) && countsAs == other.countsAs
            && day == other.day && time == other.time && partOfDay == other.partOfDay && sentPlace == other.sentPlace
            && Set(friendIds) == Set(other.friendIds) && remind == other.remind
    }
}

/// A new promise's Remind me row (specs/012-reminders, spec 7).
enum NewReminder: Codable, Equatable, Sendable {
    /// On at the server's default pings.
    case on
    case off
    case pings([ReminderItem.Ping])

    /// The switch before it's touched (Tim, 2026-12-21): on with a time or a part of the day, or with a ping picked by
    /// hand; off with none of them.
    static func startsOn(time: String?, partOfDay: DayPart? = nil, picked: [ReminderItem.Ping]?) -> Bool {
        time != nil || partOfDay != nil || picked != nil
    }

    /// The times picked by hand, and whether the default ones go with them.
    struct Kept: Equatable {
        var picked: [ReminderItem.Ping]?
        var joinsDefaults: Bool
    }

    /// The row's times once the day or time changes (Tim, 2026-12-21: code never changes a time picked by hand): the
    /// default ones taken out, as the new default takes their place; nil picked when only default ones were there.
    static func handPicked(_ picked: [ReminderItem.Ping], defaults: [ReminderItem.Ping]?) -> Kept {
        let hand = picked.filter { !(defaults ?? []).contains($0) }
        return .init(picked: hand.isEmpty ? nil : hand, joinsDefaults: hand.count < picked.count)
    }

    /// Times picked by hand with the default ones, each once, soonest first.
    static func joined(_ picked: [ReminderItem.Ping], defaults: [ReminderItem.Ping]?) -> [ReminderItem.Ping] {
        Array(Set(picked + (defaults ?? []))).sorted { ($0.day, $0.time) < ($1.day, $1.time) }
    }

    /// What the New promise card's row sends: its switch as you left it, since on with no time differs from the server's
    /// default. On with every default time passed goes as on: the server starts it off, and knows you didn't.
    static func from(on: Bool, picked: [ReminderItem.Ping]?) -> NewReminder {
        guard on else { return .off }
        return picked.map { .pings($0) } ?? .on
    }

    /// The row's switch: off when switched off, or when the default is known to be none (every default time has
    /// passed, so the server would start it off) and no time was picked. A repeat stays on: its later dates still have
    /// theirs.
    static func shownOn(
        on: Bool, picked: [ReminderItem.Ping]?, defaults: [ReminderItem.Ping]?, repeats: Bool = false
    ) -> Bool {
        on && (picked != nil || defaults != [] || repeats)
    }

    fileprivate var sent: Operations.makePromise.Input.Body.jsonPayload.reminderPayload {
        switch self {
        case .on: .init(on: true)
        case .off: .init(on: false)
        case .pings(let pings): .init(pings: pings.map { .init(day: $0.day, time: $0.time) })
        }
    }
}
