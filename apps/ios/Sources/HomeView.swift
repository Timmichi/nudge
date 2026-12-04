import Combine
import NudgeUI
import OpenAPIRuntime
import Sentry
import SwiftUI
import os

/// After sign-in: tells our API your phone's time zone (PUT /v1/me, which also makes your account the first time),
/// then shows Today. Sent again each time the app comes to the front and when the time zone changes (spec F1,
/// flows 1 and 2; plan.md "Time zone").
struct HomeView: View {
    let api: Client
    /// Back to the sign-in screen (Settings, a refused sign-in, and after deleting the account).
    let signOut: () async -> Void
    @State private var account: AccountSync.Result?
    @State private var settingsShown = false
    /// Set once a delete starts: from then on the time zone isn't sent, since PUT /v1/me would make the account again.
    @State private var deleteStarted = false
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
                NavigationStack {
                    EmptyTodayView(onSettings: { settingsShown = true })
                        .navigationDestination(isPresented: $settingsShown) {
                            SettingsView(signOut: signOut) {
                                deleteStarted = true
                                return await AccountDeletion.delete(using: api)
                            }
                        }
                }
            case .unauthorized, .failed, .timeZoneRefused:
                VStack(spacing: NudgeSpace.m) {
                    Text(message).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                        .multilineTextAlignment(.center)
                    NudgeButton("Try again", kind: .outlined) {
                        account = nil
                        attempt += 1
                    }
                    if account == .unauthorized {
                        NudgeButton("Sign out", kind: .quiet) { Task { await signOut() } }
                    }
                }
                .padding(NudgeSpace.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NudgeColor.sky.ignoresSafeArea())
            }
        }
        .task(id: attempt) {
            guard !deleteStarted else { return }
            let result = await AccountSync.send(timeZone: TimeZone.current.identifier, to: api)
            // A newer send replaced this one (the app came to the front again): its answer is the one that counts.
            guard !Task.isCancelled else { return }
            // Once Today shows, a resend that couldn't get through (offline, say) leaves it showing; the next one
            // tries again. Any other answer, a refused sign-in included, replaces it.
            if account == .ready && result == .failed { return }
            account = result
        }
        .onChange(of: scenePhase) { old, new in
            if old != .active && new == .active { attempt += 1 }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: DispatchQueue.main)
        ) { _ in
            // TimeZone.current is cached; drop the cache so the send reads the new zone.
            NSTimeZone.resetSystemTimeZone()
            attempt += 1
        }
    }

    private var message: String {
        switch account {
        case .unauthorized: "Nudge doesn't accept this sign-in."
        case .timeZoneRefused: "Nudge doesn't know your phone's time zone yet. We've been told; try again later."
        default: "Couldn't reach Nudge."
        }
    }
}

/// Sends the time zone with PUT /v1/me and says how it went.
enum AccountSync {
    enum Result: Equatable {
        case ready
        case unauthorized
        /// The server doesn't know the phone's time zone name: our bug, reported to Sentry.
        case timeZoneRefused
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
            case .badRequest(let response):
                // The zone itself stays on the phone (a private log field): it hints at where you are.
                log.error("PUT /v1/me answered 400 for the time zone \(timeZone, privacy: .private)")
                guard (try? response.body.json.error) == .bad_time_zone else { return .failed }
                // A name the server doesn't know: our bug, so it goes to Sentry, without the name.
                SentrySDK.capture(message: "PUT /v1/me refused the phone's time zone")
                return .timeZoneRefused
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
