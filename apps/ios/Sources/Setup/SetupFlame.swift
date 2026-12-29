import NudgeUI
import SwiftUI

/// Step 8: your flame and stars as the server counted them. With no flame yet, when Nudge brings them up.
struct SetupFlame: View {
    let flow: SetupFlow
    @State private var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SetupPage(title: title, line: line, main: SetupChoice(title: "Next") { flow.next() }) {
            VStack(spacing: NudgeSpace.xl) {
                if let days = flow.flameDays {
                    // A small one first, then yours.
                    StreakFlame(days: lit ? days : 0, size: 170, daysLate: flow.board?.flame?.daysLate ?? 0)
                        .scaleEffect(lit ? 1 : 0.6, anchor: .bottom)
                        // A picture here: grown with the text it's wider than the screen.
                        .dynamicTypeSize(.large)
                } else {
                    SetupAlien()
                }
                VStack(spacing: NudgeSpace.s) {
                    ForEach(flow.earned, id: \.words) { row($0) }
                }
                .padding(.horizontal, NudgeSpace.xxl)
            }
        }
        .sensoryFeedback(.success, trigger: lit) { _, _ in flow.flameDays != nil }
        .task {
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(500)) }
            withAnimation(reduceMotion ? nil : NudgeMotion.land) { lit = true }
        }
    }

    private func row(_ earned: SetupFlow.Earned) -> some View {
        HStack(spacing: NudgeSpace.xs) {
            Text(earned.words)
            Spacer(minLength: NudgeSpace.s)
            RainbowStar(size: 20, relativeTo: .body)
            Text("\(earned.stars)")
        }
        .font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
        .padding(NudgeSpace.l)
        .nudgeCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(earned.words), \(earned.stars) stars")
    }

    private var title: String {
        if let days = flow.flameDays { return "Day \(days)" }
        if flow.practice { return "Your flame shows here" }
        guard let due = flow.dueOn else { return "\(flow.name) is saved" }
        return isDue(due) ? "\(flow.name) is on Today" : "I’ll bring \(flow.name) up by \(day(due))"
    }

    private var line: String {
        if flow.flamePaused, flow.flameDays != nil {
            return "Your flame is paused. It grows again when nobody is late."
        }
        if flow.flameDays != nil || flow.practice {
            return "Your flame grows each day, as long as you’re not late for a friend."
        }
        guard let due = flow.dueOn else { return "You’ll find \(flow.name) in Friends." }
        return isDue(due)
            ? "There’s a bubble for \(flow.name) there now." : "You’ll see a bubble for \(flow.name) on Today."
    }

    /// "Sun Jan 10", kept on one line.
    private func day(_ due: String) -> String {
        RhythmLine.day(due).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Someone you already had can be due by now.
    private func isDue(_ day: String) -> Bool { day <= NudgeDay.of(.now) }
}
