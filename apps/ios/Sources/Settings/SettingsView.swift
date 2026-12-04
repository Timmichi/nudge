import NudgeUI
import SwiftUI

/// Settings (frame `Settings/default`): who you are, Sign out and Delete account. The other rows in the frame come
/// with their features.
struct SettingsView: View {
    let signOut: () async -> Void
    /// Deletes the account; true only when it's gone.
    let deleteAccount: () async -> Bool
    var showDeleteSheet = false
    @State private var deleteSheetShown = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                Chip(systemImage: "chevron.left", label: "Back") { dismiss() }
                Text("Settings").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: NudgeSpace.m) {
                    Face(image: nil)
                    Text("You").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                }
                .padding(.bottom, NudgeSpace.s)
                VStack(spacing: 0) {
                    SettingsRow("Sign out", style: .signOut) { Task { await signOut() } }
                    SettingsRow("Delete account", style: .danger) { deleteSheetShown = true }
                }
            }
            .padding(.horizontal, NudgeSpace.page)
        }
        .background(NudgeColor.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { deleteSheetShown = showDeleteSheet }
        .nudgeSheet(isPresented: $deleteSheetShown) {
            DeleteAccountSheet(delete: deleteAccount, signOut: signOut) { deleteSheetShown = false }
        }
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
