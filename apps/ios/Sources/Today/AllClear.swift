import CoreHaptics
import NudgeUI
import SwiftUI

/// Today with nothing left on it (spec F3). When the last bubble that counts today is answered, the all-clear moment
/// fills the screen, over the header and the tabs, once that day (`AllClearFilm`). Then, and whenever Today opens with
/// nothing left, the quiet all-clear until the day ends at 3 AM.
struct AllClearView: View {
    /// Today's date ("2026-12-08"): the moment plays once for it.
    let day: String
    /// Whether this is the last bubble just answered, rather than Today opening already clear.
    let justCleared: Bool
    /// The answer for that last bubble is still on its way: it brings the done pill, and Kept your word if earned.
    var answering = false
    /// A sheet, the check-in or the chat is over Today: the moment waits until it's gone.
    var covered = false
    /// Nudge's optional bubbles are still on the board: no quiet words, which would sit under them.
    var bubblesLeft = false
    @Binding var playing: Bool
    /// Today's done moments: when the last answer earned Kept your word, the moment waits for its gold pill too.
    let effects: DoneEffects
    var memory = AllClearMemory()

    /// The quiet words show: not while the moment is about to play, nor in the moment Today first empties, which is
    /// when `justCleared` is still being worked out.
    @State private var quiet = false
    @Environment(\.scenePhase) private var phase

    /// What the moment waits on: a change to any starts its wait again.
    private struct Wait: Equatable {
        let justCleared, answering, covered, bubblesLeft, active: Bool
    }

    var body: some View {
        ZStack {
            if quiet && !bubblesLeft {
                VStack(spacing: NudgeSpace.s) {
                    Text("All clear for today").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                    Text("Nothing else today. The strip above holds the rest of the week.")
                        .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, NudgeSpace.xxl * 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .task(
            id: Wait(
                justCleared: justCleared, answering: answering, covered: covered, bubblesLeft: bubblesLeft,
                active: phase == .active)
        ) {
            await clear()
        }
        .fullScreenCover(isPresented: $playing) {
            AllClearMoment(started: { memory.remember(day) }) {
                still { playing = false }
                withAnimation(NudgeMotion.settle) { quiet = true }
            }
            .presentationBackground(.clear)
        }
    }

    private func clear() async {
        // Its own full screen is up: nothing here starts again under it.
        guard !playing else { return }
        guard justCleared, !memory.played(on: day) else {
            // Today opened clear, or the moment already played today: the quiet words fade in, unless this turns out
            // to be the last bubble just answered (which ends this wait). Longer than a bubble takes to fade
            // (`NudgeMotion.Hold.leave`), so the words don't show over the ones in a dismissed question's bubble.
            // While bubbles are left the wait hasn't begun: it runs from the last one leaving.
            guard !bubblesLeft else {
                quiet = false
                return
            }
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            withAnimation(NudgeMotion.settle) { quiet = true }
            return
        }
        quiet = false
        // The moment follows the answer's pills, so it starts once the answer is in (spec F3), and only with the app
        // open: it plays once a day.
        guard !answering, !covered, phase == .active else { return }
        do {
            // After the done pill and the last bubble's own done moment, and when the answer earned Kept your word,
            // after its gold pill too (set going as the answer came in), so the two never overlap. Called off before
            // then (an Undo, a save that failed, Today left), it can still play later today.
            try await Task.sleep(for: NudgeMotion.AllClear.after)
            if let beat = effects.bonusBeat, beat + NudgeMotion.AllClear.after > .now {
                try await Task.sleep(until: beat + NudgeMotion.AllClear.after, clock: .continuous)
            }
        } catch { return }
        // Covered just as the wait ended.
        guard !Task.isCancelled else { return }
        still { playing = true }
    }

    /// The full screen comes and goes at once: the moment has its own start and end.
    private func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

/// The film with its haptic, fading to Today when it ends, is tapped, or the app leaves the screen.
private struct AllClearMoment: View {
    /// It's on screen: that's today's.
    let started: () -> Void
    let done: () -> Void
    @State private var haptic: CHHapticPatternPlayer?
    @State private var leaving = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AllClearFilm(
            onStart: {
                // Tapped away while the film was loading: nobody saw it, so it can still play today.
                guard !leaving else { return }
                started()
                haptic = DoneHaptics.shared.play(reduceMotion ? .allClearStill : .allClear(dark: scheme == .dark))
            }, onEnd: leave
        )
        .opacity(leaving ? 0 : 1)
        .onChange(of: phase) { _, phase in if phase == .background { leave() } }
        .onDisappear(perform: stopHaptic)
    }

    private func leave() {
        guard !leaving else { return }
        stopHaptic()
        withAnimation(.easeInOut(duration: NudgeMotion.AllClear.fade)) {
            leaving = true
        } completion: {
            done()
        }
    }

    private func stopHaptic() {
        try? haptic?.stop(atTime: CHHapticTimeImmediate)
        haptic = nil
    }
}

/// Which day the all-clear moment last played, on this phone, so it plays once that day: not again after an Undo and
/// a second clear, nor on reopening (spec F3).
struct AllClearMemory {
    var defaults = UserDefaults.standard
    private static let key = "allClearPlayedOn"

    func played(on day: String) -> Bool { defaults.string(forKey: Self.key) == day }

    /// Once the bubble starts to grow: not before, so a moment called off by an Undo or a failed save can still play
    /// when the day clears again.
    func remember(_ day: String) { defaults.set(day, forKey: Self.key) }
}
