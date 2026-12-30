import Foundation
import OpenAPIRuntime
import os

/// Sends one change to the server the way every save goes (spec F3, "An action that can't be saved"; decided
/// 2026-12-06): a save that couldn't get through (offline, a timeout, the server down) is tried twice more, quietly;
/// an answer is never retried. Every call it's used for is safe to repeat: the app's ids make a resend answer with what
/// was already saved (specs/005-promises, "Every call below is safe to repeat").
enum Saving {
    enum Answer<Value: Sendable>: Sendable {
        case saved(Value)
        /// The server said no, with its reason (`locked_on_its_day`, `too_late`…): trying again won't change it.
        case refused(String)
        /// Never got an answer, after the retries. `neverLeft`: there was no connection to send it on, on any try, so
        /// the server can't have it.
        case failed(neverLeft: Bool)
    }

    /// A save whose answer has nothing the screen needs.
    struct Saved: Sendable {}

    /// How many times a save that couldn't get through is tried again.
    static let retries = 2
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// Runs `attempt` until it gets an answer, at most `retries` more times, `pause` apart.
    static func send<Value: Sendable>(
        _ name: String, pause: Duration, clock: any Clock<Duration>,
        _ attempt: @Sendable () async -> Answer<Value>
    ) async -> Answer<Value> {
        var answer = await attempt()
        var tries = 0
        var neverLeft = true
        while case .failed = answer, tries < retries, !Task.isCancelled {
            tries += 1
            if case .failed(false) = answer { neverLeft = false }
            // Left the screen while waiting: no more tries.
            do { try await clock.sleep(for: pause) } catch { break }
            answer = await attempt()
        }
        if case .failed(let lastNeverLeft) = answer {
            log.error("\(name, privacy: .public) couldn't be saved")
            return .failed(neverLeft: neverLeft && lastNeverLeft)
        }
        return answer
    }

    /// The reason given when an answer came but couldn't be read: the save may well have gone through.
    static let unreadable = "unreadable"

    /// An answer the API doesn't list: a server error (5xx), a timeout (408) or "too many" (429) is worth trying
    /// again; anything else the server said is its answer.
    static func undocumented<Value>(_ status: Int) -> Answer<Value> {
        status >= 500 || status == 408 || status == 429 ? .failed(neverLeft: false) : .refused("http_\(status)")
    }

    /// A call that threw. An answer that came but couldn't be read is final, since trying again would read the same;
    /// anything else (offline, the server unreachable, a sign-in token that couldn't be refreshed) got no answer and is
    /// worth trying again.
    static func thrown<Value>(_ error: any Error) -> Answer<Value> {
        // The server answered (a response came) but it couldn't be read, whatever the reason.
        if let client = error as? ClientError, client.response != nil { return .refused(unreadable) }
        let cause = (error as? ClientError)?.underlyingError ?? error
        return cause is DecodingError
            ? .refused(unreadable)
            : .failed(neverLeft: (cause as? URLError).map { noConnection.contains($0.code) } ?? false)
    }

    /// iOS had no way to reach the server at all.
    private static let noConnection: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
        .internationalRoamingOff,
    ]
}
