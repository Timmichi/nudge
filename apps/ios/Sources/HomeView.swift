import OpenAPIRuntime
import SwiftUI
import os

/// The empty page after sign-in. It makes or updates your account with this phone's time zone (PUT /v1/me) and
/// shows the id it answers, which proves the whole chain works: the app's session token, our API, its check with
/// Supabase, and the database. F1 task 8 replaces this page with the empty Today.
/// System styling only: NudgeUI comes with the first feature that draws a screen.
struct HomeView: View {
    let api: Client
    /// Xcode builds only: a real session can't be sent to the Mac's server over http (plan.md, iOS), so the refused
    /// page offers a way back to the sign-in screen and its Test sign-in.
    var signOut: (() async -> Void)?
    @State private var me: MeResult?
    /// Bumped by "Try again", which runs the request again.
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 8) {
            Text("Signed in")
                .font(.title2.bold())
            switch me {
            case nil:
                ProgressView()
            case .id(let id):
                Text(id)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("me-id")
            case .unauthorized, .failed:
                Text(me == .unauthorized ? "The server doesn't accept this sign-in." : "Couldn't reach the server.")
                    .foregroundStyle(.secondary)
                Button("Try again") {
                    me = nil
                    attempt += 1
                }
                if me == .unauthorized, let signOut {
                    Button("Sign out") { Task { await signOut() } }
                }
            }
        }
        .padding()
        .task(id: attempt) { me = await MeResult.load(from: api) }
    }
}

/// What PUT /v1/me answered, in the three ways the page shows it.
enum MeResult: Equatable {
    case id(String)
    case unauthorized
    case failed

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    static func load(from api: Client) async -> MeResult {
        do {
            switch try await api.putMe(body: .json(.init(timeZone: TimeZone.current.identifier))) {
            case .ok(let ok):
                do {
                    return .id(try ok.body.json.id)
                } catch {
                    log.error(
                        "PUT /v1/me answered 200 but its body couldn't be read: \(String(describing: error), privacy: .public)"
                    )
                    return .failed
                }
            case .unauthorized:
                log.error("PUT /v1/me answered 401")
                return .unauthorized
            case .badRequest:
                log.error("PUT /v1/me refused this phone's time zone: \(TimeZone.current.identifier, privacy: .public)")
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
