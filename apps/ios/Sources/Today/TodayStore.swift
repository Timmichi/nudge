import Foundation
import NudgeUI
import Observation

/// Today's board and the pill under its day strip (specs/004-today; specs/005-promises): it reads GET /v1/today, and
/// lives in HomeView so the board stays put while you're on another tab.
@MainActor @Observable final class TodayStore {
    /// The pill under the day strip (the toast; board "Exploring · F4 promises", d).
    struct Pill: Identifiable, Equatable {
        enum Kind: Equatable {
            /// What you changed: "Moved to Sat" over "No Kept your word bonus".
            case note(String, detail: String?)
            /// "Reminders are coming soon", until F11.
            case soon
        }

        let id: String
        let kind: Kind
    }

    private(set) var result: TodayBoard.Result?
    private(set) var pill: Pill?
    let api: Client
    private let clock: any Clock<Duration>

    /// - Parameter clock: what times the pill (a fake one in tests).
    init(api: Client, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.clock = clock
    }

    var board: TodayBoard? {
        guard case .loaded(let board) = result else { return nil }
        return board
    }

    /// Reads Today. A failed read keeps the board already showing; the next one tries again.
    func load() async {
        let loaded = await TodayBoard.load(from: api)
        // A newer load replaced this one (Try again, back from Settings, a new day): its answer is the one that counts.
        guard !Task.isCancelled else { return }
        if case .loaded = result, loaded == .failed { return }
        result = loaded
    }

    /// Forgets the board, so the screen shows it loading again (Try again).
    func forget() { result = nil }

    /// Shows a pill, which goes by itself when Undo's 6 s are up (or when another takes its place).
    func show(_ kind: Pill.Kind) {
        let shown = Pill(id: UUID().uuidString, kind: kind)
        pill = shown
        Task {
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if pill?.id == shown.id { pill = nil }
        }
    }
}
