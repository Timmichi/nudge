import SwiftUI

extension View {
    /// Opens `mail` once it's set: iOS's mail sheet; without Apple's Mail, another mail app through a mailto: link;
    /// with neither, an alert saying where to write. `sent`: Send was tapped in the mail sheet.
    func supportMail(_ mail: Binding<SupportMail?>, sent: @escaping () -> Void = {}) -> some View {
        modifier(SupportMailModifier(mail: mail, sent: sent))
    }

    /// Report on something Nudge's AI wrote (spec 010, decision 8): pressing and holding it offers Report, which opens
    /// iOS's mail sheet to the support address with its words and the id the server logged it by. Nothing without an
    /// id: the app's own lines aren't the AI's.
    @ViewBuilder func reportable(_ words: String, id: String?) -> some View {
        if let id { modifier(Reportable(words: words, id: id)) } else { self }
    }
}

private struct SupportMailModifier: ViewModifier {
    @Binding var mail: SupportMail?
    let sent: () -> Void
    @State private var noMail = false
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .sheet(
                item: Binding {
                    MailSheet.canSend ? mail : nil
                } set: {
                    mail = $0
                }
            ) { mail in
                MailSheet(mail: mail) { didSend in
                    if didSend { sent() }
                    self.mail = nil
                }
                .ignoresSafeArea()
            }
            .onChange(of: mail) { _, mail in
                guard let mail, !MailSheet.canSend else { return }
                self.mail = nil
                guard let link = mail.link else {
                    noMail = true
                    return
                }
                openURL(link) { opened in noMail = !opened }
            }
            .alert("Mail isn't set up on this phone", isPresented: $noMail) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Write to \(SupportMail.address).")
            }
    }
}

private struct Reportable: ViewModifier {
    let words: String
    let id: String
    @State private var mail: SupportMail?

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Report", systemImage: "flag") { mail = .report(words, id: id) }
            }
            .supportMail($mail)
    }
}
