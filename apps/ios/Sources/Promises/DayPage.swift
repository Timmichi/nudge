import NudgeUI
import SwiftUI

/// The Day page inside a promise's sheet (specs/013-edit-in-place, "Moving the day", Tim 2026-12-16): Back named after
/// the promise, "Which day?", then the month with what's on each day (no quick-pick days: Tim, 2026-12-16). A tapped
/// day only shows what's on it; nothing moves until its maroon button ("Move to Sat", "Choose Sat" on a new promise),
/// under what the move costs, if anything (Tim, 2026-12-16: "when I click on a different date, it just automatically
/// confirms, and that's not something that I want to do"). Then the page slides back to the card, where the move saves
/// as every change does. Back, or a swipe from the left edge, changes nothing.
struct DayPage: View {
    /// The promise's day as the card shows it.
    @Binding var day: String
    /// The server's today.
    let today: String
    let plans: [String: [DayPicker.Plan]]
    /// The words Back goes back to ("Basketball with Sam").
    let back: String
    let saveLine: SheetSaveLine?
    /// A new promise: "Choose Sun" in place of "Move to Sun".
    let isNew: Bool
    /// What moving to a day costs; nil when nothing.
    let cost: (String) -> MoveCost?
    /// The rhythm warning for a day; nil when it keeps every rhythm.
    let warning: (String) -> MoveWarning?
    let close: () -> Void
    /// A day tapped other than the promise's own: it waits for its button, unsaved.
    @State private var waiting: String?

    var body: some View {
        let shown = waiting ?? day
        NudgeSheet(title: "Which day?", saveLine: saveLine, back: SheetBack(back, go: close)) {
            DayPicker(
                selection: Binding {
                    shown
                } set: {
                    pick($0)
                }, today: today, plans: plans)
            if let warning = warning(shown) {
                MoveWarningLine(warning: warning)
            }
        } footer: {
            if let waiting {
                if let cost = cost(waiting) { MoveCostLine(cost: cost) }
                NudgeButton(button(for: waiting), systemImage: "calendar") {
                    day = waiting
                    close()
                }
            }
        }
    }

    /// A tap selects the day and shows what's on it; the promise's own day again takes the button away.
    private func pick(_ picked: String) {
        guard DayPicker.canPick(picked, today: today) else { return }
        waiting = picked == day ? nil : picked
    }

    /// "Move to Sun", or "Move to today"; on a new promise, "Choose Sun".
    private func button(for picked: String) -> String {
        if let cost = cost(picked) { return cost.button }
        let words = MoveCost.words(picked, today: today)
        return isNew ? "Choose \(words)" : "Move to \(words)"
    }
}
