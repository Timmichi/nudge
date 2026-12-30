import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession

/// The app's only way to call the API: the client generated from apps/api/openapi.json (Generated/).
enum APIClient {
    /// `accessToken` returns the current Supabase session's token, or nil when signed out. If it throws (the
    /// session couldn't be refreshed), the call fails instead of going out without a token. `copy` keeps what the pages
    /// read, for opening with no connection; one with nobody signed in keeps nothing.
    static func make(
        config: AppConfig,
        transport: any ClientTransport = URLSessionTransport(),
        copy: SavedCopy = SavedCopy(),
        accessToken: @escaping @Sendable () async throws -> SessionToken?
    ) -> Client {
        Client(
            serverURL: config.apiBaseURL,
            // The server writes moments with milliseconds ("2026-12-08T20:00:00.000Z", Recently deleted's deletedAt),
            // which the default ISO 8601 reader refuses.
            configuration: .init(dateTranscoder: .iso8601WithFractionalSeconds),
            transport: transport,
            middlewares: [copy, BearerTokenMiddleware(accessToken: accessToken)]
        )
    }
}

/// A session's access token, and whether it belongs to a test user (Supabase's anonymous sign-in).
struct SessionToken: Sendable {
    let value: String
    let isTestUser: Bool
}

/// Adds "Authorization: Bearer <token>" to every request while signed in. Over plain http (only the Mac's server, in
/// Debug builds) it adds only a test user's token: anyone on the same Wi-Fi can read plain http, and a real session's
/// token would let them act as that account. Without it the Mac's server answers 401 (plan.md, iOS).
struct BearerTokenMiddleware: ClientMiddleware {
    let accessToken: @Sendable () async throws -> SessionToken?

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        if let token = try await accessToken(), token.isTestUser || baseURL.scheme?.lowercased() == "https" {
            request.headerFields[.authorization] = "Bearer \(token.value)"
        }
        return try await next(request, body, baseURL)
    }
}
