import Foundation
import NudgeUI
import OpenAPIRuntime

/// The calls for a promise that repeats (specs/016-repeats, plan.md "Routes"), each read into `Saving.Answer`. The same
/// call sent twice changes nothing more.
enum RegularCalls {
    /// POST /regulars/:id/end, Stop repeating: its dates after today go, today's and earlier stay.
    static func end(_ api: Client, id: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.endRegular(path: .init(id: id)) {
            case .ok: return .saved(.init())
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /regulars/:id/undo: the dates are back, within 10 s of stopping.
    static func undoEnd(_ api: Client, id: String) async -> Saving.Answer<Saving.Saved> {
        do {
            switch try await api.undoEndRegular(path: .init(id: id)) {
            case .ok: return .saved(.init())
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// What a skip's Undo and its question need. `askToEnd`: the date before or after it is off too.
    typealias Skipped = Operations.skipRegularDate.Output.Ok.Body.jsonPayload

    /// POST /regulars/:id/skip, Skip this one: its date on `day` is called off, also one not made yet. A resend with the
    /// same `actionId` answers the skip already made.
    static func skip(_ api: Client, id: String, actionId: String, day: String) async -> Saving.Answer<Skipped> {
        do {
            switch try await api.skipRegularDate(
                path: .init(id: id), body: .json(.init(actionId: actionId, day: day)))
            {
            case .ok(let ok): return .saved(try ok.body.json)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// GET /repeats/preview: how a repeat reads on a card ("Every Tue"), its first date, and the tray's last line.
    typealias Preview = Operations.previewRepeat.Output.Ok.Body.jsonPayload

    /// - Parameter times: the clock times it pings at on each date; none when Remind me is off.
    /// - Returns: nil when it can't be read.
    static func preview(_ api: Client, _ pick: RepeatPick, startsOn: String, times: [String]) async -> Preview? {
        let sent = pick.sent(from: startsOn)
        guard let every = Operations.previewRepeat.Input.Query.everyPayload(rawValue: sent.every.rawValue) else {
            return nil
        }
        return try? await api.previewRepeat(
            query: .init(
                every: every, interval: sent.interval, weekdays: sent.weekdays, monthDay: sent.monthDay,
                startsOn: startsOn, times: times.isEmpty ? nil : times)
        ).ok.body.json
    }

    typealias New = Operations.makeRegular.Input.Body.jsonPayload

    /// POST /regulars, a promise that repeats. A resend with the same `actionId` answers the repeat already made.
    /// - Parameter fromBubbleId: the saved promise that becomes its first date.
    static func make(
        _ api: Client, actionId: String, _ fields: PromiseCalls.Fields, repeats: Components.Schemas.RepeatInput,
        remind: New.remindPayload?, fromBubbleId: String?
    ) async -> Saving.Answer<Components.Schemas.Regular> {
        // The API's kinds are the same seven words as CountsAs's.
        guard let kind = New.countsAsPayload(rawValue: fields.countsAs.rawValue) else { return .refused("bad_request") }
        let fields = fields.trimmed
        let body = New(
            actionId: actionId, makes: .promise, friendIds: fields.friendIds, text: fields.text,
            details: fields.details.isEmpty ? nil : fields.details, countsAs: kind, place: fields.sentPlace,
            time: fields.time, partOfDay: fields.partOfDay.flatMap { .init(rawValue: $0.rawValue) },
            _repeat: repeats, remind: remind, fromBubbleId: fromBubbleId)
        return await send(api, body)
    }

    /// POST /regulars with `body`.
    private static func send(_ api: Client, _ body: New) async -> Saving.Answer<Components.Schemas.Regular> {
        do {
            switch try await api.makeRegular(body: .json(body)) {
            case .created(let made): return .saved(try made.body.json.regular)
            case .ok(let ok): return .saved(try ok.body.json.regular)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// Promise it, on a new promise that repeats.
    /// - Parameter first: what an earlier try with no answer sent. It may have made the repeat, which this then changes
    ///   to what the card says now.
    static func makeNew(
        _ api: Client, actionId: String, _ fields: PromiseCalls.Fields, first: PromiseCalls.Fields?,
        repeats: Components.Schemas.RepeatInput, reminder: NewReminder
    ) async -> Saving.Answer<Bool> {
        // Remind me stays as it was first sent, so its times are counted from the day it had then.
        guard let remind = reminder.forEveryDate((first ?? fields).day) else {
            return .refused("pings_out_of_reach")
        }
        let made = await make(
            api, actionId: actionId, fields, repeats: repeats, remind: remind, fromBubbleId: nil)
        guard case .saved(let regular) = made, let first, !first.sameAsSent(fields) else {
            return made.map { _ in true }
        }
        return await change(
            api, id: regular.id, from: first, to: fields, remind: nil,
            repeats: first.day == fields.day ? nil : repeats
        ).map { _ in true }
    }

    /// One of a repeat's pings: "a day before at 9 AM".
    typealias Ping = Change.remindPayload.pingsPayloadPayload
    typealias Change = Operations.changeRegular.Input.Body.jsonPayload

    /// PATCH /regulars/:id, every date from today on: only what changed from `before`. A day isn't the repeat's.
    /// - Parameters:
    ///   - remind: Remind me, when one of its pings was picked by hand.
    ///   - repeats: how it repeats, when that changes with them.
    static func change(
        _ api: Client, id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields,
        remind: Change.remindPayload?, repeats: Components.Schemas.RepeatInput? = nil
    ) async -> Saving.Answer<Components.Schemas.Regular> {
        var body = Change()
        var remove: [Change.removePayloadPayload] = []
        let (before, after) = (before.trimmed, after.trimmed)
        if after.text != before.text { body.text = after.text }
        if after.details != before.details { body.details = after.details }
        if after.countsAs != before.countsAs {
            guard let kind = Change.countsAsPayload(rawValue: after.countsAs.rawValue) else {
                return .refused("bad_request")
            }
            body.countsAs = kind
        }
        if after.time != before.time {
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
        body.remind = remind
        body._repeat = repeats.map { .init(value1: $0) }
        let answer = await send(api, id: id, body)
        guard case .saved(let regular) = answer, remind == nil, let on = after.remind.on, on != before.remind.on else {
            return answer
        }
        // The switch alone goes with the repeat's own pings, as it answered them: left out, they'd be the default's.
        let own = regular.remind.pings.map { $0.map { Ping(daysBefore: $0.daysBefore, time: $0.time) } }
        return await send(api, id: id, .init(remind: .init(on: on, pings: own)))
    }

    /// PATCH /regulars/:id with `body`.
    static func send(_ api: Client, id: String, _ body: Change) async
        -> Saving.Answer<
            Components.Schemas.Regular
        >
    {
        do {
            switch try await api.changeRegular(path: .init(id: id), body: .json(body)) {
            case .ok(let ok): return .saved(try ok.body.json.regular)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

extension RegularCalls {
    /// A repeating reminder as its card, or its row in the tray, changed it (specs/016-repeats, rule 7): the words, the
    /// details, the friend and the pings are every date's; only a new day is this date's own.
    struct ReminderChange {
        /// This date's new day; nil when it stays where it is.
        private(set) var day: String?
        fileprivate var body = Change()
        /// This date's pings, counted from its day.
        fileprivate let before: Set<Ping>
        fileprivate let after: Set<Ping>
        /// How every date repeats from now on.
        fileprivate let repeats: Change._repeatPayload?

        /// nil when a ping isn't from 7 days before to the day itself, all a repeat can hold.
        init?(_ was: ReminderItem, to fields: ReminderDraft) {
            let from = was.day ?? ""
            let to = fields.happensOn ?? from
            guard let pings = RemindChange(pings: fields.pings ?? was.pings).forEveryDate(to) else { return nil }
            before = Set(RemindChange(pings: was.pings).forEveryDate(from) ?? [])
            after = Set(pings)
            if to != from { day = to }
            let what = fields.what.trimmingCharacters(in: .whitespacesAndNewlines)
            let details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
            if what != was.what { body.text = what }
            if details != was.details { body.details = details }
            if fields.friendId != was.friendId { body.friendIds = fields.friendId.map { [$0] } ?? [] }
            repeats = fields.repeats.map { .init(value1: $0) }
            if before == after {
                body._repeat = repeats
            } else if body == Change() {
                // Sent as it is when only the pings changed: the answer has the repeat's own.
                body.text = what
            }
        }

        /// Something every date gets. It ends the Undo of this one's new day on the server.
        var isEveryDates: Bool { body != Change() }
    }

    /// POST /regulars, a reminder that repeats from the card's day on, or `was`, a saved one, that starts to. A resend
    /// with the same `actionId` answers the repeat already made.
    /// - Parameter again: an earlier try from this card may have made it, so what the card says now is sent as a change
    ///   too.
    static func makeReminder(
        _ api: Client, actionId: String, _ fields: ReminderDraft, repeats: Components.Schemas.RepeatInput,
        again: Bool, from was: ReminderItem? = nil
    ) async -> Saving.Answer<ReminderItem> {
        let (day, asked) = (fields.happensOn ?? repeats.startsOn, fields.pings ?? was?.pings ?? [])
        guard let pings = RemindChange(pings: asked).forEveryDate(day) else { return .refused("pings_out_of_reach") }
        let what = fields.what.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
        let friends = fields.friendId.map { [$0] } ?? []
        var answer = await send(
            api,
            New(
                actionId: actionId, makes: .reminder, friendIds: friends, text: what,
                details: details.isEmpty ? nil : details, _repeat: repeats,
                remind: .init(on: true, pings: pings.map { .init(daysBefore: $0.daysBefore, time: $0.time) }),
                fromReminderId: was?.id))
        if case .saved(let made) = answer, again {
            answer = await send(
                api, id: made.id,
                .init(
                    friendIds: friends, text: what, details: details, _repeat: .init(value1: repeats),
                    remind: .init(on: true, pings: pings)))
        }
        // Until Today is read again. A new one has its repeat's id, since its dates aren't in the answer.
        return answer.map { made in
            ReminderItem(
                id: was?.id ?? made.id, friendId: fields.friendId, what: what, details: details, day: day, pings: asked,
                repeats: made.words, regularId: made.id)
        }
    }

    /// Sends what changed. A new day goes first, so the server counts the pings from it; with an `actionId` it has an
    /// Undo.
    static func changeReminder(
        _ api: Client, _ was: ReminderItem, of id: String, to fields: ReminderDraft, actionId: String? = nil
    ) async -> Saving.Answer<ReminderItem> {
        guard let change = ReminderChange(was, to: fields) else { return .refused("pings_out_of_reach") }
        var shown = was
        if let day = change.day {
            let moved = await ReminderCalls.newDay(api, id: was.id, actionId: actionId ?? UUID().uuidString, day: day)
            guard case .saved(let there) = moved, change.isEveryDates else { return moved }
            shown = there
        }
        guard change.isEveryDates else { return .saved(shown) }
        var answer = await send(api, id: id, change.body)
        if case .saved(let regular) = answer, change.before != change.after {
            // Only what changed, on the repeat's own list: this date can lack one of its pings, or still have one that
            // rang before it was taken off.
            let own = regular.remind.pings?.map { Ping(daysBefore: $0.daysBefore, time: $0.time) }
            let pings = Set(own ?? regular.time.map { [Ping(daysBefore: 0, time: $0)] } ?? [])
                .subtracting(change.before.subtracting(change.after)).union(change.after.subtracting(change.before))
                .sorted { ($1.daysBefore, $0.time) < ($0.daysBefore, $1.time) }
            // A new repeat goes with them: the server asks its pings whether today is still to come.
            answer = await send(
                api, id: id, .init(_repeat: change.repeats, remind: .init(on: !pings.isEmpty, pings: pings)))
            shown.pings = fields.pings ?? shown.pings
        }
        // Until Today is read again.
        shown.what = change.body.text ?? shown.what
        shown.details = change.body.details ?? shown.details
        shown.friendId = fields.friendId
        return answer.map { [shown] regular in
            var shown = shown
            shown.repeats = regular.words
            return shown
        }
    }
}

extension RepeatPick {
    /// How a saved repeat comes back, as the tray shows it.
    init(_ saved: Components.Schemas.Repeat) {
        let every: Every =
            switch saved.every {
            case .day: .day
            case .week: .week
            case .month: .month
            }
        self.init(
            every: every, interval: saved.interval ?? 1, weekdays: saved.weekdays ?? [], monthDay: saved.monthDay,
            endsOn: saved.endsOn)
    }

    /// As the server takes it, counted from `startsOn`.
    func sent(from startsOn: String) -> Components.Schemas.RepeatInput {
        let every: Components.Schemas.RepeatInput.everyPayload =
            switch self.every {
            case .day: .day
            case .week: .week
            case .month: .month
            }
        return .init(
            every: every, interval: interval == 1 ? nil : interval, weekdays: weekdays.isEmpty ? nil : weekdays,
            monthDay: monthDay, startsOn: startsOn, endsOn: endsOn)
    }
}
