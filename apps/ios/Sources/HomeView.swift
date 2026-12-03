import OpenAPIRuntime
import SwiftUI
import os

/// The empty page after sign-in. It asks our API who you are (GET /v1/me) and shows the id it answers,
/// which proves the whole chain works: the app's session token, our API, and its check with Supabase.
/// System styling only: NudgeUI comes with the first feature that draws a screen.
struct HomeView: View {
    let api: Client
    @State private var me: MeResult?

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
            case .unauthorized:
                Text("The server doesn't accept this sign-in.")
                    .foregroundStyle(.secondary)
            case .failed:
                Text("Couldn't reach the server.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .task { me = await MeResult.load(from: api) }
    }
}

/// What GET /v1/me answered, in the three ways the page shows it.
enum MeResult: Equatable {
    case id(String)
    case unauthorized
    case failed

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    static func load(from api: Client) async -> MeResult {
        do {
            switch try await api.getMe() {
            case .ok(let ok):
                return .id(try ok.body.json.id)
            case .unauthorized:
                log.error("GET /v1/me answered 401")
                return .unauthorized
            case .undocumented(let statusCode, _):
                log.error("GET /v1/me answered \(statusCode, privacy: .public)")
                return .failed
            }
        } catch {
            log.error("GET /v1/me failed: \(String(describing: error), privacy: .public)")
            return .failed
        }
    }
}
