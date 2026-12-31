import NudgeUI
import SwiftUI

/// How Sign out goes: what isn't saved yet is sent first, and it asks before losing any (spec 015, "One running list", and
/// specs/020-offline, "Saving").
struct SignOut {
    /// What comes before signing out.
    enum First: Equatable {
        /// Notes and other changes still not saved, which signing out would lose.
        case unsaved(_ notes: Int, changes: Int = 0)
        /// Words sent now need the crisis screen.
        case crisis
    }

    /// Signs out, or answers what comes first.
    let orFirst: () async -> First?
    let anyway: () async -> Void

    /// Sends what's waiting on this phone for up to 5 seconds, all at once. Answers what comes first, if anything.
    @MainActor static func sending(notes: NoteListStore, today: TodayStore, checkIn: CheckInStore) async -> First? {
        let first = await notes.sendBeforeSignOut {
            async let changes: Void = today.sendWaiting()
            async let answers = checkIn.sendUnsent()
            _ = await (changes, answers)
        }
        let changes = today.waiting.all.count + checkIn.unsentCount
        switch first {
        case .unsaved(let notes, _): return .unsaved(notes, changes: changes)
        case nil where changes > 0: return .unsaved(0, changes: changes)
        default: return first
        }
    }

    static func question(_ notes: Int, changes: Int = 0) -> String {
        let count = notes + changes
        let what = changes == 0 ? "note" : "change"
        return count == 1
            ? "1 \(what) isn't saved yet. Sign out anyway?" : "\(count) \(what)s aren't saved yet. Sign out anyway?"
    }
}

/// A button that signs out, drawn by whoever shows it, also while notes are being sent.
struct SignOutButton<Label: View>: View {
    let signOut: SignOut
    @ViewBuilder let label: (_ sending: Bool, _ tap: @escaping () -> Void) -> Label
    @State private var sending = false
    @State private var question = ""
    @State private var asks = false
    @State private var crisisShown = false

    init(
        _ signOut: SignOut, @ViewBuilder label: @escaping (_ sending: Bool, _ tap: @escaping () -> Void) -> Label
    ) {
        self.signOut = signOut
        self.label = label
    }

    var body: some View {
        label(sending) {
            sending = true
            Task {
                let first = await signOut.orFirst()
                sending = false
                switch first {
                case .unsaved(let notes, let changes):
                    question = SignOut.question(notes, changes: changes)
                    asks = true
                case .crisis: crisisShown = true
                case nil: break
                }
            }
        }
        .confirmationDialog(question, isPresented: $asks, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await signOut.anyway() } }
            Button("Cancel", role: .cancel) {}
        }
        .crisisScreen(isPresented: $crisisShown)
    }
}

#Preview("Sign out, a note not saved") {
    SignOutButton(SignOut(orFirst: { .unsaved(1) }, anyway: {})) { sending, tap in
        SettingsGroup { SettingsRow("Sign out", style: .signOut, isLoading: sending, action: tap) }
    }
    .padding(NudgeSpace.l).frame(maxHeight: .infinity).settingsBackground()
}
