import MessageUI
import SwiftUI

/// iOS's mail sheet, filled in with `mail` to Nudge's support address. `done` says whether you tapped Send (the mail
/// then waits in Mail's outbox if the phone is offline).
struct MailSheet: UIViewControllerRepresentable {
    let mail: SupportMail
    let done: (_ sent: Bool) -> Void

    /// Apple's Mail is set up on this phone; without it the sheet can't open.
    static var canSend: Bool { MFMailComposeViewController.canSendMail() }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.setToRecipients([SupportMail.address])
        composer.setSubject(mail.subject)
        composer.setMessageBody(mail.body, isHTML: false)
        composer.mailComposeDelegate = context.coordinator
        return composer
    }

    func updateUIViewController(_ composer: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    @MainActor final class Coordinator: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }

        func mailComposeController(
            _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?
        ) {
            done(result == .sent)
        }
    }
}
