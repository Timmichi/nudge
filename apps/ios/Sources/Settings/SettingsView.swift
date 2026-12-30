import NudgeUI
import SwiftUI

/// Settings (frame `Settings/default`, option B: rounded groups): who you are, Appearance, Notifications, Privacy,
/// Recently deleted, then Sign out and Delete account, and the app version. The other rows in the frame come with their features (spec F1).
struct SettingsView: View {
    let signOut: SignOut
    /// Confirms with Apple, then deletes the account; `nil` when you closed Apple's sheet, so nothing happened.
    let deleteAccount: () async -> AccountDeletion.Outcome?
    var showDeleteSheet = false
    /// Staging and Debug builds only: samples, Next day and Start over for testing Today.
    var staging: StagingTools?
    /// Recently deleted's friends and promises; nil in the -settings preview, which has no server.
    var recentlyDeleted: RecentlyDeletedStore?
    /// Settings › Notifications' choices; nil in the -settings preview, which has no server.
    var notifications: NotificationSettingsStore?
    /// Settings › Notifications is open; HomeView opens it from the link in iOS Settings.
    var notificationsShown: Binding<Bool> = .constant(false)
    /// Settings › Privacy's "Let Nudge use AI" switch; nil in the -settings preview, which has no server.
    var aiConsent: AIConsentStore?
    /// Replay the setup is open; HomeView holds the check-in back while it is.
    var setupShown: Binding<Bool> = .constant(false)
    /// The tour of Today is open; HomeView shows it.
    var tourShown: Binding<Bool> = .constant(false)
    @State private var recentlyDeletedShown = false
    @State private var deleteSheetShown = false
    /// Nil in the -settings preview, which has no server.
    @Environment(SessionStore.self) private var session: SessionStore?
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.xl) {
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
                if notifications != nil {
                    SettingsGroup("Nudge") {
                        SettingsRow("Notifications") { notificationsShown.wrappedValue = true }
                    }
                }
                if let aiConsent, aiConsent.allowed != nil || aiConsent.loadFailed { privacy(aiConsent) }
                if recentlyDeleted != nil {
                    SettingsGroup {
                        SettingsRow("Recently deleted", subtitle: "Friends, promises, reminders and notes, for 30 days")
                        {
                            recentlyDeletedShown = true
                        }
                    }
                }
                if session != nil {
                    SettingsGroup {
                        SettingsRow("Replay the setup", subtitle: "Practice. Nothing is saved.") {
                            setupShown.wrappedValue = true
                        }
                        SettingsRow(
                            "Show me around",
                            subtitle: "A short tour of Today, then a tip on each tab. Nothing is saved."
                        ) {
                            tourShown.wrappedValue = true
                        }
                    }
                }
                #if NUDGE_TEST_ERROR_BUTTON
                    if let staging { StagingTodayGroup(tools: staging) }
                #endif
                SettingsGroup {
                    SignOutButton(signOut) { sending, tap in
                        SettingsRow("Sign out", style: .signOut, isLoading: sending, action: tap)
                    }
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
        .pageBar(side: NudgeSpace.l, bottom: NudgeSpace.xl) {
            Chip(systemImage: "chevron.left", label: "Back") { dismiss() }
        }
        .settingsBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { deleteSheetShown = showDeleteSheet }
        .task { await aiConsent?.load() }
        .nudgeSheet(
            isPresented: Binding {
                aiConsent?.sheetShown ?? false
            } set: {
                aiConsent?.sheetShown = $0
            }
        ) {
            if let aiConsent {
                AgentConsentSheet(
                    allowing: aiConsent.allowing, allow: { Task { await aiConsent.allow() } }, notNow: aiConsent.notNow)
            }
        }
        .fullScreenCover(isPresented: setupShown) {
            SetupReplay { setupShown.wrappedValue = false }
        }
        .navigationDestination(isPresented: notificationsShown) {
            if let notifications { NotificationsView(store: notifications) }
        }
        .navigationDestination(isPresented: $recentlyDeletedShown) {
            if let recentlyDeleted { RecentlyDeletedView(store: recentlyDeleted) }
        }
        .nudgeSheet(isPresented: $deleteSheetShown) {
            DeleteAccountSheet(delete: deleteAccount, signOut: signOut) { deleteSheetShown = false }
        }
    }

    /// Privacy (board "Exploring · Settings › Privacy · take back AI consent", Tim's OK 2026-12-21): off happens at once;
    /// on asks with the consent sheet first.
    private func privacy(_ aiConsent: AIConsentStore) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            SettingsGroup("Privacy") {
                SettingsSwitchRow(
                    "Let Nudge use AI", subtitle: aiConsent.subtitle,
                    isOn: Binding {
                        aiConsent.allowed ?? false
                    } set: { on in
                        Task { await aiConsent.turn(on: on) }
                    }
                )
                .disabled(aiConsent.saving || aiConsent.allowed == nil)
            }
            Group {
                if aiConsent.loadFailed {
                    Button("Couldn't check this. Try again") { Task { await aiConsent.load() } }
                        .foregroundStyle(NudgeColor.danger)
                } else if aiConsent.saveFailed {
                    Text("Couldn't save that change. Try again.").foregroundStyle(NudgeColor.danger)
                }
                if let note = aiConsent.note { Text(note).foregroundStyle(NudgeColor.quiet) }
            }
            .font(NudgeFont.settingsSubtitle).padding(.horizontal, NudgeSpace.l)
        }
    }

    /// "Nudge 1.0 (87)": the version and build, so a bug report says which build it came from.
    private static var version: String { SupportMail.appVersion }
}

/// The delete sheet (frame `Settings/delete-account`, spec F1 flow 4): type `delete`, then confirm with Apple. Deleted:
/// signs out, which shows the sign-in screen. Anything else: stays, and says what to do.
struct DeleteAccountSheet: View {
    let delete: () async -> AccountDeletion.Outcome?
    let signOut: SignOut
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
        NudgeSheet(
            eyebrow: "Delete account", title: "Delete your account?",
            message: "Everything goes: your friends, promises, notes and stars. It can't be undone."
        ) {
            SignOutButton(signOut) { sending, tap in
                NudgeButton(
                    "Just need a break? Sign out instead.", kind: .quiet, isLoading: sending, action: tap)
            }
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
                        await signOut.anyway()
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
        .nudgeSheetStaysOpen(isDeleting)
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

#Preview("Settings") { SettingsView(signOut: .init(orFirst: { nil }, anyway: {}), deleteAccount: { .failed }) }
#Preview("Delete sheet") {
    SettingsView(
        signOut: .init(orFirst: { nil }, anyway: {}), deleteAccount: { .failed }, showDeleteSheet: true)
}
