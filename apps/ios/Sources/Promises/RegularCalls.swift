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
            time: fields.time, _repeat: repeats, remind: remind, fromBubbleId: fromBubbleId)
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

    /// One of a repeat's pings: "a day before at 9 AM".
    typealias Ping = Change.remindPayload.pingsPayloadPayload
    typealias Change = Operations.changeRegular.Input.Body.jsonPayload

    /// PATCH /regulars/:id, every date from today on: only what changed from `before`. A day isn't the repeat's.
    /// - Parameter remind: Remind me, when one of its pings was picked by hand.
    static func change(
        _ api: Client, id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields,
        remind: Change.remindPayload?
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
            if let time = after.time { body.time = time } else { remove.append(.time) }
        }
        if after.sentPlace != before.sentPlace {
            if let place = after.sentPlace { body.place = place } else { remove.append(.place) }
        }
        if !remove.isEmpty { body.remove = remove }
        if after.friendIds != before.friendIds { body.friendIds = after.friendIds }
        body.remind = remind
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
