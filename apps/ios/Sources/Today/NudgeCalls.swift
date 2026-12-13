import Foundation
import OpenAPIRuntime

/// Answering a nudge no (specs/006-nudges): Skip for good, or Not today for a rhythm nudge. Each answers the change Undo
/// takes back; the action's id makes a resend change nothing.
enum NudgeCalls {
    /// POST /bubbles/:id/skip: a just-in-time or birthday nudge, for good, at no cost.
    static func skip(_ api: Client, id: String, actionId: String) async -> Saving.Answer<String> {
        do {
            switch try await api.skipNudge(path: .init(id: id), body: .json(.init(actionId: actionId))) {
            case .ok(let ok): return .saved(try ok.body.json.changeId)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/not-today: a rhythm nudge goes to tomorrow; never on its due day.
    static func notToday(_ api: Client, id: String, actionId: String) async -> Saving.Answer<String> {
        do {
            switch try await api.notTodayNudge(path: .init(id: id), body: .json(.init(actionId: actionId))) {
            case .ok(let ok): return .saved(try ok.body.json.changeId)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}
