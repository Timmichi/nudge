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

    /// PATCH /regulars/:id, every date from today on: only what changed from `before`. A day isn't the repeat's.
    static func change(
        _ api: Client, id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields
    ) async -> Saving.Answer<Saving.Saved> {
        typealias Body = Operations.changeRegular.Input.Body.jsonPayload
        var body = Body()
        var remove: [Body.removePayloadPayload] = []
        let (before, after) = (before.trimmed, after.trimmed)
        if after.text != before.text { body.text = after.text }
        if after.details != before.details { body.details = after.details }
        if after.countsAs != before.countsAs {
            guard let kind = Body.countsAsPayload(rawValue: after.countsAs.rawValue) else {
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
        do {
            switch try await api.changeRegular(path: .init(id: id), body: .json(body)) {
            case .ok: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}
