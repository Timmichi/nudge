import Combine
import NudgeUI
import SwiftUI

/// "We caught up" from a friend's menu (specs/008-stars-streak, "Logging an earlier day"; board b2): today or one of the
/// six days before, what you did, and anything to remember.
struct CaughtUpSheet: View {
    let friend: FriendItem
    let photo: Image?
    let store: FriendsStore
    /// What was saved, before the sheet closes: the Friends list shows its done pill.
    let saved: (FriendsStore.CaughtUp) -> Void
    let close: () -> Void
    /// Made once per sheet, so Save after a failed try sends the same id and never makes a second catch-up.
    @State private var id = UUID()
    @State private var kind: CountsAs?
    @State private var remember = ""
    @FocusState private var rememberTyping: Bool
    /// The day it happened ("2026-12-28"); nil is today.
    @State private var day: String?
    @State private var today = Self.today()
    @State private var isSaving = false
    /// A try went out and its answer didn't come back. It may have been saved, so what was sent stays as it was and
    /// Save sends the same again.
    @State private var failed = false

    var body: some View {
        NudgeSheet {
            Group {
                CaughtUpPicks(
                    name: friend.initialsName, photo: photo, days: [today] + EarlierDay.before(today), across: 4,
                    day: day ?? today, kind: $kind
                ) {
                    day = $0 == today ? nil : $0
                }
                // A few lines as it wraps, then it scrolls, as Welcome back's note does (`RememberField`).
                NudgeField("Anything to remember about \(plainName(friend.name))?") {
                    VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                        TextField("Optional", text: $remember, axis: .vertical).lineLimit(1...4)
                            .submitLabel(.done).focused($rememberTyping)
                            .accessibilityIdentifier("caught-up-remember")
                            .limited($remember, to: .details)
                            // Its ✓ key puts the keyboard away, as when it was one line; pasted lines stay.
                            .onChange(of: remember) { old, typed in
                                guard let kept = TypedChange.withoutReturn(from: old, to: typed) else { return }
                                remember = TypedLimit.details.fitted(kept, from: old)
                                rememberTyping = false
                            }
                        LimitCounter(text: remember, limit: .details)
                    }
                }
            }
            // Locked while saving, so what's saved is what's shown.
            .disabled(isSaving || failed)
            if failed {
                Text("Couldn’t save that. Try again.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton(
                kind == nil ? "Pick what you did" : "Save", systemImage: kind == nil ? nil : "checkmark",
                isLoading: isSaving, action: save
            )
            .disabled(kind == nil)
            NudgeButton("Cancel", kind: .quiet, action: close).disabled(isSaving)
        }
        .nudgeSheetStaysOpen(isSaving)
        // After midnight today is another day: a choice no longer among the seven goes back to today.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in
            guard !failed else { return }
            today = Self.today()
            if let picked = day, !EarlierDay.before(today).contains(picked) { day = nil }
        }
    }

    private func save() {
        guard let kind, !isSaving else { return }
        isSaving = true
        failed = false
        Task {
            if let made = await store.caughtUp(friend.id, id: id, countsAs: kind, remember: remember, day: day) {
                saved(made)
                close()
            } else {
                failed = true
            }
            isSaving = false
        }
    }

    /// Nudge's today, which starts at 3 AM; saved as today, it's sent without a day and the server fills in its own.
    static func today(from now: Date = .now) -> String { NudgeDay.of(now) }
}
