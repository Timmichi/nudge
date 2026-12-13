import NudgeUI
import SwiftUI

/// Today with nothing left on it (spec F3; frames `UpNext/all-clear-moment` and `UpNext/all-clear`). When the last open
/// bubble of the day is answered, the all-clear moment plays once that day: the friends done today bloom out in their
/// own circles, gather and spiral into the middle, a star blinks there, and "All clear" settles, naming who heard from
/// you. Then, and whenever Today opens with nothing left, the quiet all-clear until the day ends. With Reduce Motion on
/// the moment is a fade to the quiet state; its haptic plays either way.
struct AllClearView: View {
    /// Today's date ("2026-12-08"): the moment plays once for it.
    let date: String
    /// Who is on today, done ones included.
    let faces: [StripFace]
    /// Whether this is the last bubble just answered, rather than Today opening already clear.
    let justCleared: Bool
    var memory = AllClearMemory()

    @State private var start: Date?
    /// The quiet words show: not while the moment is about to play, nor in the moment Today first empties, which is
    /// when `justCleared` is still being worked out.
    @State private var quiet = false
    /// The star has blinked: the burst, made once.
    @State private var blinked = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let start {
                TimelineView(.animation) { timeline in
                    Moment(faces: Array(faces.prefix(6)), t: timeline.date.timeIntervalSince(start))
                }
                .overlay {
                    if blinked {
                        GeometryReader { geo in
                            ParticleBurst(origin: CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.4), big: true)
                        }
                    }
                }
                .transition(.opacity)
            } else if quiet {
                Words(
                    title: "All clear for today",
                    detail: "Nothing else today. The strip above holds the rest of the week."
                )
                .transition(.opacity)
            }
        }
        .task(id: justCleared) {
            guard justCleared, memory.firstClear(on: date) else {
                // Today opened clear, or the moment already played today: the quiet words fade in, unless this turns
                // out to be the last bubble just answered (which ends this wait).
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { withAnimation(NudgeMotion.settle) { quiet = true } }
                return
            }
            quiet = false
            // After the last bubble's own done moment.
            try? await Task.sleep(for: NudgeMotion.AllClear.after)
            DoneHaptics.shared.play(.allClear)
            guard !reduceMotion else {
                withAnimation(NudgeMotion.settle) { quiet = true }
                return
            }
            start = .now
            try? await Task.sleep(for: .seconds(NudgeMotion.AllClear.blink))
            blinked = true
            try? await Task.sleep(for: .seconds(NudgeMotion.AllClear.settled - NudgeMotion.AllClear.blink))
            try? await Task.sleep(for: NudgeMotion.AllClear.hold)
            blinked = false
            withAnimation(NudgeMotion.settle) {
                start = nil
                quiet = true
            }
        }
    }

    /// "Noah, Priya, Mom and Leo heard from you today." (nil with no one: only promises to yourself).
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
        let t: Double
        typealias A = NudgeMotion.AllClear

        var body: some View {
            GeometryReader { geo in
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.4)
                ForEach(faces.indices, id: \.self) { i in
                    let start = Double(i) / Double(faces.count) * 2 * .pi - .pi / 2
                    let shake = A.shake * (t < A.gather ? 0 : t < A.collapse ? 0.3 : 0.5)
                    FriendFace(name: faces[i].name, photo: faces[i].photo, size: A.faceSize)
                        .scaleEffect(t < A.collapse ? min(1, 0.05 + t / 0.5) : max(0.05, 1 - (t - A.collapse) / 0.35))
                        .opacity(t < A.blink ? 1 : 0)
                        .position(
                            x: center.x + radius * cos(start + angle) + shake * sin(t * 50 + Double(i)),
                            y: center.y + radius * sin(start + angle) + shake * 0.6 * cos(t * 68 + Double(i)))
                }
                Image(systemName: "star.fill")
                    .font(NudgeFont.pageTitle)
                    .foregroundStyle(NudgeColor.sparkle)
                    .shadow(color: NudgeColor.gold, radius: 24)
                    .scaleEffect(t < A.blink ? 0.01 : min(1.5, 0.01 + (t - A.blink) / (A.settle - A.blink) * 1.5))
                    .opacity(t >= A.blink && t < A.settled ? 1 : 0)
                    .position(center)
                if t >= A.settle {
                    Words(title: "All clear", detail: AllClearView.heard(faces.map(\.name)), big: true)
                        .opacity(min(1, (t - A.settle) / (A.settled - A.settle)))
                        .offset(y: geo.size.height * 0.12)
                }
            }
        }

        /// How far the faces are from the centre: out on the bloom, a little in as they gather, to nothing on the
        /// collapse (easing in, fastest at the end).
        private var radius: CGFloat {
            if t < A.gather { return A.bloomRadius * CGFloat(1 - pow(1 - min(t / 0.9, 1), 3)) }
            if t < A.collapse {
                return A.bloomRadius + (A.gatherRadius - A.bloomRadius) * CGFloat((t - A.gather) / 0.4)
            }
            let k = min(1, (t - A.collapse) / (A.blink - A.collapse))
            return A.gatherRadius * CGFloat(1 - k * k)
        }

        /// How far they've turned: slowly as they bloom, faster as they gather, fastest as they spiral in.
        private var angle: Double {
            let bloom = min(t / A.gather, 1)
            var a = .pi / 3 * bloom * bloom
            if t > A.gather { a += 1.2 * .pi * pow(min((t - A.gather) / 0.4, 1), 2) }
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

    /// True the first time it's asked for `date`, and remembers it.
    func firstClear(on date: String) -> Bool {
        guard defaults.string(forKey: Self.key) != date else { return false }
        defaults.set(date, forKey: Self.key)
        return true
    }
}
