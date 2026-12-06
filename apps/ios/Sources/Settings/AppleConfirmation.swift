import AuthenticationServices
import UIKit

/// Asks Apple to confirm it's you (Face ID) before deleting your account, and hands back the one-time code the server
/// gives Apple to remove Nudge from your Apple ID (spec F1, flow 4). No name or email is asked for.
@MainActor final class AppleConfirmation: NSObject {
    enum Result: Equatable {
        case code(String)
        /// You closed Apple's sheet: nothing is deleted.
        case cancelled
        case failed
    }

    private var continuation: CheckedContinuation<Result, Never>?
    /// Kept alive while Apple's sheet is open.
    private var controller: ASAuthorizationController?

    static func ask() async -> Result {
        await AppleConfirmation().run()
    }

    private func run() async -> Result {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = []
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    private func finish(_ result: Result) {
        continuation?.resume(returning: result)
        continuation = nil
        controller = nil
    }
}

extension AppleConfirmation: ASAuthorizationControllerDelegate {
    nonisolated func authorizationController(
        controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        let code = credential?.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        MainActor.assumeIsolated { finish(code.map { .code($0) } ?? .failed) }
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController, didCompleteWithError error: any Error
    ) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        MainActor.assumeIsolated { finish(cancelled ? .cancelled : .failed) }
    }
}

extension AppleConfirmation: ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let key = scenes.flatMap(\.windows).first(where: \.isKeyWindow) { return key }
            // Settings is on screen, so there is always a scene; a bare window on it is only a fallback.
            guard let scene = scenes.first else { preconditionFailure("No window scene to show Apple's sheet on") }
            return ASPresentationAnchor(windowScene: scene)
        }
    }
}
