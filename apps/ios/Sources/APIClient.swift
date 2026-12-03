import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession

/// The app's only way to call the API: the client generated from apps/api/openapi.json (Generated/).
enum APIClient {
    /// `accessToken` returns the current Supabase session token, or nil when signed out. If it throws (the
    /// session couldn't be refreshed), the call fails instead of going out without a token.
    static func make(
        config: AppConfig,
        transport: any ClientTransport = URLSessionTransport(),
        accessToken: @escaping @Sendable () async throws -> String?
    ) -> Client {
        Client(
            serverURL: config.apiBaseURL,
            transport: transport,
            middlewares: [BearerTokenMiddleware(accessToken: accessToken)]
        )
    }
}

/// Adds "Authorization: Bearer <token>" to every request while signed in.
struct BearerTokenMiddleware: ClientMiddleware {
    let accessToken: @Sendable () async throws -> String?

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        if let token = try await accessToken() {
            request.headerFields[.authorization] = "Bearer \(token)"
        }
        return try await next(request, body, baseURL)
    }
}
