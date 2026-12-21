import UIKit
import UniformTypeIdentifiers

#if NUDGE_TEST_ERROR_BUTTON
    /// Settings › Staging's "Copy sign-in for the chat inspector" (Staging and Debug builds only): your access token
    /// on the clipboard, for the inspector on your Mac (apps/api/evals/inspector), which keeps it on the Mac only.
    @MainActor enum InspectorSignIn {
        /// The row's identifier, which scripts/ios-archive.sh searches built apps for: Production must never have it.
        static let rowID = "copy-inspector-sign-in"
        /// How long the token stays on the phone's clipboard: long enough to paste on the Mac (Universal Clipboard),
        /// short enough that an app opened afterwards finds nothing.
        static let onClipboard: TimeInterval = 60
        /// Marks that tell Mac clipboard managers (Raycast, Paste, Maccy) not to keep it in their history
        /// (nspasteboard.org); Universal Clipboard carries them to the Mac with the text.
        static let concealed = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]

        /// Copies the token `token` gives and answers what the row says under it, with the minutes the token has left.
        static func copy(
            _ token: () async throws -> (value: String, expiresAt: Date), to pasteboard: UIPasteboard = .general,
            now: Date = .now
        ) async -> String {
            do {
                let (value, expiresAt) = try await token()
                var item: [String: Any] = [UTType.utf8PlainText.identifier: value]
                for marker in concealed { item[marker] = Data() }
                pasteboard.setItems([item], options: [.expirationDate: now.addingTimeInterval(onClipboard)])
                let minutes = Int(expiresAt.timeIntervalSince(now) / 60)
                return "Copied. Paste it in the inspector on your Mac within a minute. It works for \(minutes) minutes."
            } catch {
                return "Couldn't copy your sign-in. Check you're online, then try again."
            }
        }
    }
#endif
