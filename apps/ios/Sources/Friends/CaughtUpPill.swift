import NudgeUI
import SwiftUI

/// The last "We caught up", for its done pill.
struct DonePill: Equatable {
    let made: FriendsStore.CaughtUp
    let name: String
}

/// The done pill for the last "We caught up", on Friends and on a friend's page: what you did, its stars and Undo, until
/// `NudgeMotion.undoWindow` ends.
struct CaughtUpPill: View {
    @Binding var done: DonePill?
    /// An Undo that didn't go through, for the page to say.
    @Binding var problem: String?
    let store: FriendsStore

    var body: some View {
        if let done {
            pills(done)
                .padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.s)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: done.made.changeId) {
                    try? await Task.sleep(for: NudgeMotion.undoWindow)
                    if !Task.isCancelled && self.done == done { withAnimation(NudgeMotion.settle) { self.done = nil } }
                }
        }
    }

    private func pills(_ done: DonePill) -> ToastStack {
        let stars = done.made.stars > 0 ? done.made.stars : nil
        // Saved by an earlier try, whose Undo time has passed: the pill without Undo.
        if done.made.earlier {
            return ToastStack(
                Toast(
                    done.made.kind.done(with: done.name), systemImage: done.made.kind.systemImage, stars: stars),
                message: done.made.changeId)
        }
        return DoneToast(done.made.kind, with: done.name, stars: stars, weekFull: done.made.weekFull) { undo(done) }
            .stack(message: done.made.changeId)
    }

    private func undo(_ shown: DonePill) {
        withAnimation(NudgeMotion.settle) { done = nil }
        Task {
            problem =
                await store.undo(shown.made)
                ? nil : "Couldn't undo catching up with \(shown.name). It's still saved."
        }
    }
}
