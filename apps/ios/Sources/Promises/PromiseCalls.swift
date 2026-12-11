import Foundation
import OpenAPIRuntime

/// The answering calls (specs/005-promises, "The API"), each read into `Saving.Answer`: the server's answer, its
/// reason for saying no, or nothing (worth a retry). The ids sent make each one safe to repeat.
enum PromiseCalls {
    /// What keeping it earned, and the change Undo takes back.
    struct Kept: Sendable {
        let stars: Int
        let keptYourWord: Int
        /// All your stars now.
        let starTotal: Int
        let changeId: String
    }

    /// POST /bubbles/:id/done. `friendIds` only for some of its friends ("I went anyway" sends Sam's).
    static func keep(_ api: Client, id: String, actionId: String, friendIds: [String]?) async -> Saving.Answer<Kept> {
        do {
            switch try await api.keepBubble(
                path: .init(id: id), body: .json(.init(actionId: actionId, friendIds: friendIds)))
            {
            case .ok(let ok):
                let body = try ok.body.json
                return .saved(
                    Kept(
                        stars: body.stars.kind, keptYourWord: body.stars.keptYourWord, starTotal: body.starTotal,
                        changeId: body.changeId))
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
}
