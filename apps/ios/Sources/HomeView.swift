import NudgeUI
import OpenAPIRuntime
import SwiftUI
import os

/// After sign-in: tells our API your phone's time zone (PUT /v1/me, which also makes your account the first time),
/// then shows Today. Sent again each time the app comes to the front and when the time zone changes (spec F1,
/// flows 1 and 2; plan.md "Time zone").
struct HomeView: View {
    let api: Client
    /// Xcode builds only: a way back to the sign-in screen when the server refuses this sign-in (plan.md, iOS).
    var signOut: (() async -> Void)?
    @State private var account: AccountSync.Result?
    /// Bumped to send the time zone again.
    @State private var attempt = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch account {
            case nil:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(NudgeColor.sky.ignoresSafeArea())
            case .ready:
                EmptyTodayView()
            case .unauthorized, .failed:
                VStack(spacing: NudgeSpace.m) {
                    Text(account == .unauthorized ? "Nudge doesn't accept this sign-in." : "Couldn't reach Nudge.")
                        .font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    NudgeButton("Try again", kind: .outlined) {
                        account = nil
                        attempt += 1
                    }
                    if account == .unauthorized, let signOut {
                        NudgeButton("Sign out", kind: .quiet) { Task { await signOut() } }
                    }
                }
                .padding(NudgeSpace.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NudgeColor.sky.ignoresSafeArea())
            }
        }
        .task(id: attempt) {
            let result = await AccountSync.send(timeZone: TimeZone.current.identifier, to: api)
            // Once Today shows, a failed resend (offline, say) leaves it showing; the next one tries again.
            if account != .ready || result == .ready { account = result }
        }
        .onChange(of: scenePhase) { old, new in
            if old != .active && new == .active { attempt += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in attempt += 1 }
    }
}

/// Sends the time zone with PUT /v1/me and says how it went.
enum AccountSync {
    enum Result: Equatable {
        case ready
        case unauthorized
        case failed
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    static func send(timeZone: String, to api: Client) async -> Result {
        do {
            switch try await api.putMe(body: .json(.init(timeZone: timeZone))) {
            case .ok:
                return .ready
            case .unauthorized:
                log.error("PUT /v1/me answered 401")
                return .unauthorized
            case .badRequest:
                // The phone sent a time zone name the server doesn't know: a bug to fix, not something to retry.
                log.error("PUT /v1/me refused the time zone \(timeZone, privacy: .public)")
                return .failed
            case .undocumented(let statusCode, _):
                log.error("PUT /v1/me answered \(statusCode, privacy: .public)")
                return .failed
            }
        } catch let error where isCancellation(error) {
            // The page went away (signed out, say) while the call ran: nothing failed, nothing to log.
            return .failed
        } catch {
            log.error("PUT /v1/me failed: \(String(describing: error), privacy: .public)")
            return .failed
        }
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        let cause = (error as? ClientError)?.underlyingError ?? error
        return cause is CancellationError || (cause as? URLError)?.code == .cancelled
    }
}
