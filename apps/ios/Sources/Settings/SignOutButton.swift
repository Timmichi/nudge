import NudgeUI
import SwiftUI

/// How Sign out goes: notes not saved yet are sent first, and it asks before losing any (spec 015, "One running list").
struct SignOut {
    /// What comes before signing out.
    enum First: Equatable {
        /// Notes still not saved, which signing out would lose.
        case unsaved(Int)
        /// Words sent now need the crisis screen.
        case crisis
    }

    /// Signs out, or answers what comes first.
    let orFirst: () async -> First?
    let anyway: () async -> Void

    static func question(_ unsaved: Int) -> String {
        unsaved == 1
            ? "1 note isn't saved yet. Sign out anyway?" : "\(unsaved) notes aren't saved yet. Sign out anyway?"
    }
}

/// A button that signs out, drawn by whoever shows it, also while notes are being sent.
struct SignOutButton<Label: View>: View {
    let signOut: SignOut
    @ViewBuilder let label: (_ sending: Bool, _ tap: @escaping () -> Void) -> Label
    @State private var sending = false
    @State private var unsaved = 0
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
                case .unsaved(let notes):
                    unsaved = notes
                    asks = true
                case .crisis: crisisShown = true
                case nil: break
                }
            }
        }
        .confirmationDialog(SignOut.question(unsaved), isPresented: $asks, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await signOut.anyway() } }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $crisisShown) { CrisisScreen { crisisShown = false } }
    }
}

#Preview("Sign out, a note not saved") {
    SignOutButton(SignOut(orFirst: { .unsaved(1) }, anyway: {})) { sending, tap in
        SettingsGroup { SettingsRow("Sign out", style: .signOut, isLoading: sending, action: tap) }
    }
    .padding(NudgeSpace.l).frame(maxHeight: .infinity).settingsBackground()
}
