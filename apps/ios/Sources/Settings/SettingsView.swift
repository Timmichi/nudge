import NudgeUI
import SwiftUI

/// Settings (frame `Settings/default`, option B: rounded groups): who you are, Appearance, then Sign out and Delete
/// account, and the app version. The other rows in the frame come with their features (spec F1).
struct SettingsView: View {
    let signOut: () async -> Void
    /// Deletes the account; true only when it's gone.
    let deleteAccount: () async -> Bool
    var showDeleteSheet = false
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
                SettingsGroup {
                    SettingsRow("Sign out", style: .signOut) { Task { await signOut() } }
                    SettingsRow("Delete account", subtitle: "Everything goes. Asks you first.", style: .danger) {
                        deleteSheetShown = true
                    }
                }
                Text(Self.version).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.quiet)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, NudgeSpace.l)
            .padding(.bottom, NudgeSpace.xxl)
        }
        .settingsBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { deleteSheetShown = showDeleteSheet }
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

/// The delete sheet (frame `Settings/delete-account`). Deleted: signs out, which shows the sign-in screen. Anything
/// else: stays, and says so.
struct DeleteAccountSheet: View {
    let delete: () async -> Bool
    let signOut: () async -> Void
    let cancel: () -> Void
    @State private var isDeleting = false
    @State private var failed = false

    /// The confirm button, for the UI test (the row behind the sheet has the same words).
    static let confirmButtonID = "delete-account-confirm"

    var body: some View {
        NudgeSheet(eyebrow: "Delete account") {
            Text("Delete your account?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            Text("Everything goes: your friends, promises, notes and stars. It can't be undone.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            if failed {
                Text("Couldn't delete your account. Try again.").font(NudgeFont.textStrong)
                    .foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton("Delete account", systemImage: "trash", kind: .danger, isLoading: isDeleting) {
                // Set before the task starts, so a quick second tap can't send a second delete.
                guard !isDeleting else { return }
                isDeleting = true
                failed = false
                Task {
                    if await delete() {
                        await signOut()
                    } else {
                        failed = true
                    }
                    isDeleting = false
                }
            }
            .accessibilityIdentifier(Self.confirmButtonID)
            NudgeButton("Cancel", kind: .quiet, action: cancel).disabled(isDeleting)
        }
        // A delete under way can't be swiped away: it would look cancelled while it carries on.
        .interactiveDismissDisabled(isDeleting)
    }
}

#Preview("Settings") { SettingsView(signOut: {}, deleteAccount: { false }) }
#Preview("Delete sheet") { SettingsView(signOut: {}, deleteAccount: { false }, showDeleteSheet: true) }
