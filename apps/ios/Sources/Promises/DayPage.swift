import NudgeUI
import SwiftUI

/// The Day page inside a promise's sheet (specs/013-edit-in-place, "Moving the day", Tim 2026-12-16): Back named after
/// the promise, "Which day?", Today, Tomorrow and the next two days, then the month with what's on each day. A day
/// that costs something (or is past a friend's due day) says so at the bottom and waits for its maroon button; any
/// other day moves at once and, once the tap has shown, slides back to the card, where it saves as every change does.
/// Back, or a swipe from the left edge, changes nothing.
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
    /// A day picked that costs something: it waits for its button, unsaved.
    @State private var waiting: String?
    /// The slide back after a day with no cost; any other tap, or the page going, stops it.
    @State private var closing: Task<Void, Never>?

    var body: some View {
        let shown = waiting ?? day
        NudgeSheet(title: "Which day?", saveLine: saveLine, back: SheetBack(back, go: close)) {
            DayTiles(
                selection: Binding {
                    shown
                } set: {
                    $0.map(pick)
                },
                days: (0..<4).map { LocalDay.adding($0, to: today) }, style: .promise(today: today, due: nil))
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
        // Back, or the swipe, while a slide back is waiting: the page that opens next stays open.
        .onDisappear { closing?.cancel() }
    }

    private func pick(_ picked: String) {
        guard picked >= today else { return }
        closing?.cancel()
        guard picked != day else {
            waiting = nil
            return
        }
        if cost(picked) != nil || warning(picked) != nil {
            waiting = picked
            return
        }
        waiting = nil
        day = picked
        // The maroon day shows for a moment before the page slides back.
        closing = Task {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { close() }
        }
    }

    /// "Move to Sun", or "Move back to Fri"; on a new promise, "Choose Sun".
    private func button(for picked: String) -> String {
        if let cost = cost(picked) { return cost.button }
        let words = MoveCost.words(picked, today: today)
        return isNew ? "Choose \(words)" : "Move to \(words)"
    }
}
