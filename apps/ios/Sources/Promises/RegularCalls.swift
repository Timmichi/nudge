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
}
