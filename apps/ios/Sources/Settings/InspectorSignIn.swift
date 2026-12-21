import UIKit
import UniformTypeIdentifiers

#if NUDGE_TEST_ERROR_BUTTON
    /// Settings › Staging's "Copy sign-in for the chat inspector" (Staging and Debug builds only): your access token
    /// on the clipboard, for the inspector on your Mac (apps/api/evals/inspector), which keeps it on the Mac only.
    @MainActor enum InspectorSignIn {
        /// The row's identifier, which scripts/ios-archive.sh searches built apps for: Production must never have it.
        static let rowID = "copy-inspector-sign-in"
        /// How long the token stays on the clipboard: long enough to paste on the Mac, so other apps on the phone
        /// can't read it later.
        static let onClipboard: TimeInterval = 2 * 60

        /// Copies the token `token` gives and answers what the row says under it.
        static func copy(
            _ token: () async throws -> String, to pasteboard: UIPasteboard = .general, now: Date = .now
        ) async -> String {
            do {
                let value = try await token()
                pasteboard.setItems(
                    [[UTType.utf8PlainText.identifier: value]],
                    options: [.expirationDate: now.addingTimeInterval(onClipboard)])
                return "Copied. Paste it in the inspector on your Mac. It lasts 1 hour."
            } catch {
                return "Couldn't copy your sign-in. Check you're online, then try again."
            }
        }
    }
#endif
