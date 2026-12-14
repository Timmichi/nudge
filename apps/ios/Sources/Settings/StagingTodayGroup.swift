import NudgeUI
import SwiftUI

/// What the Staging group's rows do, each answering with what to say under its row. HomeView makes it and loads Today
/// again after each; Production builds pass nil, so Settings has no such group.
struct StagingTools {
    /// Fills Today with sample bubbles (specs/004-today, decision G).
    let addSamples: @MainActor () async -> String
    /// Moves your Nudge a day ahead and runs that night's job (specs/006-nudges, item 8).
    let nextDay: @MainActor () async -> String
    /// Clears your test data and goes back to the real today.
    let startOver: @MainActor () async -> String
}

#if NUDGE_TEST_ERROR_BUTTON
    /// Staging and Debug builds only, never Production: the Settings group for testing Today. Next day steps through a
    /// week of nudges in a minute; Start over is the only way back, so it asks first.
    struct StagingTodayGroup: View {
        let tools: StagingTools
        @State private var samplesResult: String?
        @State private var dayResult: String?
        @State private var startOverResult: String?
        /// One call at a time: further taps wait for the answer, so a quick double tap is one day, not two.
        @State private var busy = false
        @State private var confirmingStartOver = false

        var body: some View {
            SettingsGroup("Staging") {
                SettingsRow(
                    "Fill Today with samples",
                    subtitle: samplesResult ?? "Seven bubbles for your first friends. Never in the real app."
                ) {
                    run(tools.addSamples, saying: "Filling…") { samplesResult = $0 }
                }
                SettingsRow(
                    "Next day →", subtitle: dayResult ?? "Moves your Nudge a day ahead and makes that day's nudges."
                ) {
                    run(tools.nextDay, saying: "Moving a day ahead…") { dayResult = $0 }
                }
                .accessibilityIdentifier("next-day-button")
                SettingsRow(
                    "Start over",
                    subtitle: startOverResult ?? "Clears your bubbles and catch-ups, back to today. Asks you first.",
                    style: .danger
                ) {
                    confirmingStartOver = true
                }
            }
            .confirmationDialog("Start over?", isPresented: $confirmingStartOver, titleVisibility: .visible) {
                Button("Start over", role: .destructive) {
                    run(tools.startOver, saying: "Clearing…") {
                        startOverResult = $0
                        dayResult = nil
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Deletes your bubbles and each friend's catch-ups, and goes back to today. Friends, rhythms and "
                        + "birthdays stay.")
            }
        }

        private func run(
            _ action: @escaping @MainActor () async -> String, saying waiting: String,
            show: @escaping @MainActor (String) -> Void
        ) {
            guard !busy else { return }
            busy = true
            show(waiting)
            Task {
                show(await action())
                busy = false
            }
        }
    }
#endif
