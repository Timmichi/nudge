import OpenAPIRuntime
import os

/// Deletes your account with DELETE /v1/me (spec F1, flow 4). Only a 204 counts as deleted; anything else, a 401
/// included, means try again (plan.md, "Settings/delete-account").
enum AccountDeletion {
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// True only when the server answered 204: the account and everything in it is gone.
    static func delete(using api: Client) async -> Bool {
        do {
            switch try await api.deleteMe() {
            case .noContent:
                return true
            case .unauthorized:
                log.error("DELETE /v1/me answered 401")
            case .serviceUnavailable:
                // Our data is gone but the Supabase sign-in isn't yet; trying again finishes it (plan.md).
                log.error("DELETE /v1/me answered 503")
            case .undocumented(let statusCode, _):
                log.error("DELETE /v1/me answered \(statusCode, privacy: .public)")
            }
        } catch {
            log.error("DELETE /v1/me failed: \(String(describing: error), privacy: .public)")
        }
        return false
    }
}
