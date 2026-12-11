import NudgeUI
import SwiftUI

/// Settings (frame `Settings/default`, option B: rounded groups): who you are, Appearance, Recently deleted, then Sign
/// out and Delete account, and the app version. The other rows in the frame come with their features (spec F1).
struct SettingsView: View {
    let signOut: () async -> Void
    /// Confirms with Apple, then deletes the account; `nil` when you closed Apple's sheet, so nothing happened.
    let deleteAccount: () async -> AccountDeletion.Outcome?
    var showDeleteSheet = false
    /// Staging and Debug builds only: fills Today with sample bubbles and says how it went.
    var addSamples: (@MainActor () async -> String)?
    /// Recently deleted's friends and promises; nil in the -settings preview, which has no server.
    var recentlyDeleted: RecentlyDeletedStore?
    @State private var recentlyDeletedShown = false
    @State private var samplesResult: String?
    /// One fill at a time: further taps wait for the answer.
    @State private var filling = false
    @State private var deleteSheetShown = false
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.xl) {
                Chip(systemImage: "chevron.left", label: "Back") { dismiss() }
                Text("Settings").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                SettingsGroup {
                    HStack(spacing: NudgeSpace.m) {
                        Face(image: nil, size: Face.settingsSize)
                        Text("You").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, NudgeSpace.l)
                }
                SettingsGroup("Look") {
                    SettingsChoiceRow(
                        "Appearance", subtitle: "Dark is Obsidian. Changes right away.",
                        options: Appearance.allCases.map { ($0, $0.label) }, selection: $appearance)
                }
                if recentlyDeleted != nil {
                    SettingsGroup {
                        SettingsRow("Recently deleted", subtitle: "Friends and promises, for 30 days") {
                            recentlyDeletedShown = true
                        }
                    }
                }
                #if NUDGE_TEST_ERROR_BUTTON
                    if let addSamples {
                        SettingsGroup("Staging") {
                            SettingsRow(
                                "Fill Today with samples",
                                subtitle: samplesResult
                                    ?? "Seven bubbles for your first friends. Never in the real app."
                            ) {
                                guard !filling else { return }
                                filling = true
                                samplesResult = "Filling…"
                                Task {
                                    samplesResult = await addSamples()
                                    filling = false
                                }
                            }
                        }
                    }
                #endif
                SettingsGroup {
                    SettingsRow("Sign out", style: .signOut) { Task { await signOut() } }
                    SettingsRow("Delete account", subtitle: "Everything goes. Asks you first.", style: .danger) {
                        deleteSheetShown = true
                    }
                }
                #if NUDGE_TEST_ERROR_BUTTON
                    SendTestErrorGroup()
                #endif
                Text(Self.version).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.quiet)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, NudgeSpace.l)
            .padding(.bottom, NudgeSpace.xxl)
        }
        .settingsBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { deleteSheetShown = showDeleteSheet }
        .navigationDestination(isPresented: $recentlyDeletedShown) {
            if let recentlyDeleted { RecentlyDeletedView(store: recentlyDeleted) }
        }
        .nudgeSheet(isPresented: $deleteSheetShown) {
            DeleteAccountSheet(delete: deleteAccount, signOut: signOut) { deleteSheetShown = false }
        }
    }

    /// "Nudge 1.0 (87)": the version and build, so a bug report says which build it came from.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Nudge \(short) (\(build))"
    }
}

/// The delete sheet (frame `Settings/delete-account`, spec F1 flow 4): type `delete`, then confirm with Apple. Deleted:
/// signs out, which shows the sign-in screen. Anything else: stays, and says what to do.
struct DeleteAccountSheet: View {
    let delete: () async -> AccountDeletion.Outcome?
    let signOut: () async -> Void
    let cancel: () -> Void
    @State private var typed = ""
    @State private var isDeleting = false
    @State private var problem: AccountDeletion.Outcome?

    /// For the UI test (the row behind the sheet has the same words).
    static let confirmButtonID = "delete-account-confirm"
    static let confirmFieldID = "delete-account-type-delete"

    /// The word you type to turn the button on, in any letter case.
    private var confirmed: Bool { typed.trimmingCharacters(in: .whitespaces).lowercased() == "delete" }

    var body: some View {
        NudgeSheet(eyebrow: "Delete account") {
            Text("Delete your account?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            Text("Everything goes: your friends, promises, notes and stars. It can't be undone.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            NudgeButton("Just need a break? Sign out instead.", kind: .quiet) { Task { await signOut() } }
                .disabled(isDeleting)
            NudgeField("Type delete to confirm") {
                TextField("delete", text: $typed)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
                    .accessibilityIdentifier(Self.confirmFieldID)
            }
            if let message {
                Text(message).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton("Delete account", systemImage: "trash", kind: .danger, isLoading: isDeleting) {
                // Set before the task starts, so a quick second tap can't send a second delete.
                guard !isDeleting else { return }
                isDeleting = true
                problem = nil
                Task {
                    let outcome = await delete()
                    if outcome == .deleted {
                        await signOut()
                    } else {
                        problem = outcome
                    }
                    isDeleting = false
                }
            }
            .disabled(!confirmed)
            .accessibilityIdentifier(Self.confirmButtonID)
            NudgeButton("Cancel", kind: .quiet, action: cancel).disabled(isDeleting)
        }
        // A delete under way can't be swiped away: it would look cancelled while it carries on.
        .interactiveDismissDisabled(isDeleting)
    }

    private var message: String? {
        switch problem {
        case nil, .deleted: nil
        case .appleRefused: "Apple didn't confirm it's you. Try again."
        case .notYou: "That's a different Apple ID. Use the one you signed in to Nudge with."
        case .failed: "Couldn't delete your account. Try again."
        }
    }
}

#Preview("Settings") { SettingsView(signOut: {}, deleteAccount: { .failed }) }
#Preview("Delete sheet") { SettingsView(signOut: {}, deleteAccount: { .failed }, showDeleteSheet: true) }
