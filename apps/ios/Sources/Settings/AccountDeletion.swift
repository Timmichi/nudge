import OpenAPIRuntime
import os

/// Deletes your account with DELETE /v1/me (spec F1, flow 4), sending the code from confirming with Apple. Only a 204
/// counts as deleted (plan.md, "Settings/delete-account").
enum AccountDeletion {
    enum Outcome: Equatable {
        /// 204: the account and everything in it is gone.
        case deleted
        /// Apple's code was refused (expired or already used): confirm with Apple again.
        case appleRefused
        /// The code came from a different Apple ID than the one signed in.
        case notYou
        /// Anything else, a 401 and a 503 included: nothing to do but try again.
        case failed
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// - Parameter appleCode: the code from confirming with Apple; `nil` only for a test user, which has no Apple ID.
    static func delete(using api: Client, appleCode: String?) async -> Outcome {
        do {
            switch try await api.deleteMe(body: .json(.init(appleAuthorizationCode: appleCode))) {
            case .noContent:
                return .deleted
            case .badRequest(let response):
                log.error("DELETE /v1/me answered 400")
                return (try? response.body.json.error) == .apple_code_refused ? .appleRefused : .failed
            case .forbidden:
                log.error("DELETE /v1/me answered 403: a different Apple ID")
                return .notYou
            case .unauthorized:
                log.error("DELETE /v1/me answered 401")
            case .serviceUnavailable:
                // Our data may be gone but the Supabase sign-in isn't yet; trying again finishes it (plan.md).
                log.error("DELETE /v1/me answered 503")
            case .undocumented(let statusCode, _):
                log.error("DELETE /v1/me answered \(statusCode, privacy: .public)")
            }
        } catch {
            // Only the error's type: its full description includes the request, and so Apple's one-time code
            // (from CodeRabbit).
            log.error("DELETE /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        return .failed
    }
}
