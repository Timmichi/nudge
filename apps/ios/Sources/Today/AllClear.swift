import CoreHaptics
import NudgeUI
import SwiftUI

/// Today with nothing left on it (spec F3; frames `UpNext/all-clear-moment` and `UpNext/all-clear`). When the last open
/// bubble of the day is answered, the all-clear moment plays once that day: the friends done today bloom out in their
/// own circles, gather and spiral into the middle, a star blinks there, and "All clear" settles, naming who heard from
/// you. Then, and whenever Today opens with nothing left, the quiet all-clear until the day ends. With Reduce Motion on
/// the moment is a fade to the quiet state; its haptic plays either way.
struct AllClearView: View {
    /// Today's date ("2026-12-08"): the moment plays once for it.
    let day: String
    /// Who is on today, done ones included.
    let faces: [StripFace]
    /// Whether this is the last bubble just answered, rather than Today opening already clear.
    let justCleared: Bool
    /// The answer for that last bubble is still on its way: it brings the done pill, and Kept your word if earned.
    var answering = false
    /// Nudge's optional bubbles are still on the board: the moment plays without the quiet words, which would sit under
    /// them.
    var bubblesLeft = false
    @Binding var playing: Bool
    /// Today's done moments: when the last answer earned Kept your word, the moment waits for its gold pill too.
    let effects: DoneEffects
    var memory = AllClearMemory()

    @State private var start: Date?
    /// The quiet words show: not while the moment is about to play, nor in the moment Today first empties, which is
    /// when `justCleared` is still being worked out.
    @State private var quiet = false
    /// The star has blinked: the burst, made once.
    @State private var blinked = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private typealias A = NudgeMotion.AllClear

    var body: some View {
        ZStack {
            if let start {
                TimelineView(.animation) { timeline in
                    Moment(
                        faces: Array(faces.prefix(6)), heard: heard,
                        t: timeline.date.timeIntervalSince(start))
                }
                .overlay {
                    if blinked {
                        GeometryReader { geo in
                            ParticleBurst(
                                origin: CGPoint(x: geo.size.width / 2, y: geo.size.height * A.center), big: true)
                        }
                    }
                }
                .transition(.opacity)
            } else if playing {
                // With Reduce Motion, over the bubbles left: the moment's own last words, held as long.
                Words(title: "All clear", detail: heard, big: true).transition(.opacity)
            } else if quiet && !bubblesLeft {
                Words(
                    title: "All clear for today",
                    detail: "Nothing else today. The strip above holds the rest of the week."
                )
                .transition(.opacity)
            }
        }
        .task(id: [justCleared, answering]) {
            guard justCleared, !memory.played(on: day) else {
                // Today opened clear, or the moment already played today: the quiet words fade in, unless this turns
                // out to be the last bubble just answered (which ends this wait). Longer than a bubble takes to fade
                // (`NudgeMotion.Hold.leave`), so the words don't show over the ones in a dismissed question's bubble.
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                // A moment cut short (Today closed after the blink, then opened again) ends here too.
                blinked = false
                withAnimation(NudgeMotion.settle) {
                    start = nil
                    quiet = true
                }
                return
            }
            quiet = false
            // The moment follows the answer's pills, so it starts once the answer is in (spec F3).
            guard !answering else { return }
            // Called off (an Undo, a save that failed, Today closed): its haptic stops, nothing more plays, and it can play
            // again today.
            var haptic: CHHapticPatternPlayer?
            do {
                // After the done pill and the last bubble's own done moment, and when the answer earned Kept your
                // word, after its gold pill too (set going as the answer came in), so the two never overlap.
                try await Task.sleep(for: A.after)
                if let beat = effects.bonusBeat, beat + A.after > .now {
                    try await Task.sleep(until: beat + A.after, clock: .continuous)
                }
                haptic = DoneHaptics.shared.play(.allClear)
                guard !reduceMotion else {
                    memory.remember(day)
                    if bubblesLeft {
                        withAnimation(NudgeMotion.settle) { playing = true }
                        defer { withAnimation(NudgeMotion.settle) { playing = false } }
                        try await Task.sleep(for: A.hold)
                    }
                    withAnimation(NudgeMotion.settle) { quiet = true }
                    return
                }
                start = .now
                playing = true
                defer { playing = false }
                try await Task.sleep(for: .seconds(A.blink))
                blinked = true
                memory.remember(day)
                try await Task.sleep(for: .seconds(A.settled - A.blink))
                try await Task.sleep(for: A.hold)
            } catch {
                try? haptic?.stop(atTime: CHHapticTimeImmediate)
                start = nil
                blinked = false
                return
            }
            blinked = false
            withAnimation(NudgeMotion.settle) {
                start = nil
                quiet = true
            }
        }
    }

    private var heard: String? { Self.heard(faces.map { plainName($0.name) }) }

    /// "Noah, Priya, Mom and Leo heard from you today." (nil with no one).
    static func heard(_ names: [String]) -> String? {
        guard let last = names.last else { return nil }
        let who = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
        return "\(who) heard from you today."
    }

    private struct Words: View {
        let title: String
        let detail: String?
        var big = false

        var body: some View {
            VStack(spacing: NudgeSpace.s) {
                Text(title).font(big ? NudgeFont.pageTitle : NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                if let detail {
                    Text(detail).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, NudgeSpace.xxl * 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The moment `t` seconds in: bloom, gather, collapse, blink, settle (times in `NudgeMotion.AllClear`).
    private struct Moment: View {
        let faces: [StripFace]
        /// Everyone's names, though only the first circles show.
        let heard: String?
        let t: Double

        var body: some View {
            GeometryReader { geo in
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height * A.center)
                ForEach(faces.indices, id: \.self) { i in
                    let start = Double(i) / Double(faces.count) * 2 * .pi - .pi / 2
                    let shake = A.shake * (t < A.gather ? 0 : t < A.collapse ? 0.3 : 0.5)
                    FriendFace(name: faces[i].name, photo: faces[i].photo, size: A.faceSize)
                        .scaleEffect(
                            t < A.collapse ? min(1, 0.05 + t / A.faceIn) : max(0.05, 1 - (t - A.collapse) / A.faceOut)
                        )
                        .opacity(t < A.blink ? 1 : 0)
                        .position(
                            x: center.x + radius * cos(start + angle) + shake * sin(t * 50 + Double(i)),
                            y: center.y + radius * sin(start + angle) + shake * 0.6 * cos(t * 68 + Double(i)))
                }
                RainbowStar(size: 36, relativeTo: .largeTitle)
                    .shadow(color: NudgeColor.gold, radius: A.glow)
                    .scaleEffect(t < A.blink ? 0.01 : min(1.5, 0.01 + (t - A.blink) / (A.settle - A.blink) * 1.5))
                    .opacity(t >= A.blink && t < A.settled ? 1 : 0)
                    .position(center)
                if t >= A.settle {
                    Words(title: "All clear", detail: heard, big: true)
                        .opacity(min(1, (t - A.settle) / (A.settled - A.settle)))
                        .offset(y: geo.size.height * A.wordsBelow)
                }
            }
        }

        /// How far the faces are from the centre: out on the bloom, a little in as they gather, to nothing on the
        /// collapse (easing in, fastest at the end).
        private var radius: CGFloat {
            if t < A.gather { return A.bloomRadius * CGFloat(1 - pow(1 - min(t / A.bloomed, 1), 3)) }
            if t < A.collapse {
                return A.bloomRadius + (A.gatherRadius - A.bloomRadius) * CGFloat((t - A.gather) / A.gatherTime)
            }
            let k = min(1, (t - A.collapse) / (A.blink - A.collapse))
            return A.gatherRadius * CGFloat(1 - k * k)
        }

        /// How far they've turned: slowly as they bloom, faster as they gather, fastest as they spiral in.
        private var angle: Double {
            let bloom = min(t / A.gather, 1)
            var a = .pi / 3 * bloom * bloom
            if t > A.gather { a += 1.2 * .pi * pow(min((t - A.gather) / A.gatherTime, 1), 2) }
            if t > A.collapse { a += 2.4 * .pi * pow(min((t - A.collapse) / (A.blink - A.collapse), 1), 2) }
            return a
        }
    }
}

/// Which day the all-clear moment last played, on this phone, so it plays once that day: not again after an Undo and
/// a second clear, nor on reopening (spec F3).
struct AllClearMemory {
    var defaults = UserDefaults.standard
    private static let key = "allClearPlayedOn"

    func played(on day: String) -> Bool { defaults.string(forKey: Self.key) == day }

    /// Once the star has blinked (or, with Reduce Motion, once the haptic has played): not before, so a moment cut
    /// short by an Undo or a failed save can still play when the day clears again.
    func remember(_ day: String) { defaults.set(day, forKey: Self.key) }
}
