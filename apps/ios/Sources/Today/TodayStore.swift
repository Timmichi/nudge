import Foundation
import NudgeUI
import Observation

/// Today's board and what you do on it (specs/004-today; specs/005-promises steps 9 and 13): it reads GET /v1/today,
/// answers promises, and shows the pill under the day strip. An answer shows at once: the bubble leaves the board
/// before the server has answered. If the save can't get through, it's tried twice more quietly; if it still can't,
/// the board is put back as it was and the pill says "Couldn't save · Try again" (spec F3, decided 2026-12-06).
@MainActor @Observable final class TodayStore {
    /// The pill under the day strip (the toast; board "Exploring · F4 promises", d).
    struct Pill: Identifiable, Equatable {
        enum Kind: Equatable {
            /// The done pill: for friends, the kind and their names; for yourself (`kind` nil), its words.
            case done(CountsAs?, String, stars: Int, keptYourWord: Int)
            /// What you changed: "Called off" over "Basketball with Sam".
            case note(String, detail: String?)
            /// "Reminders are coming soon", until F11.
            case soon
            /// A save that didn't get through; tapping it tries again.
            case couldntSave
        }

        let id: String
        let kind: Kind
        /// What Undo takes back; nil when there's nothing to undo.
        let undo: Undo?
    }

    /// A change Undo can take back for 6 s (the server allows 10).
    struct Undo: Equatable {
        let bubbleId: String
        let changeId: String
    }

    private(set) var result: TodayBoard.Result?
    private(set) var pill: Pill?
    let api: Client
    private let clock: any Clock<Duration>
    private let retryPause: Duration
    /// The save behind "Couldn't save · Try again", sent again with the same ids.
    private var retry: (() async -> Void)?

    /// - Parameters:
    ///   - clock: what times the pill and the pauses between retries (a fake one in tests).
    init(api: Client, clock: any Clock<Duration> = ContinuousClock(), retryPause: Duration = .milliseconds(700)) {
        self.api = api
        self.clock = clock
        self.retryPause = retryPause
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
    func show(_ kind: Pill.Kind, undo: Undo? = nil) {
        let shown = Pill(id: undo?.changeId ?? UUID().uuidString, kind: kind, undo: undo)
        pill = shown
        Task {
            try? await clock.sleep(for: NudgeMotion.undoWindow)
            if pill?.id == shown.id { pill = nil }
        }
    }

    /// Already showed up: stars, the bonus if earned, and Undo. "I went anyway" sends only Sam's id.
    func keep(_ promise: PromiseItem, friendIds: [String]? = nil) async {
        let actionId = UUID().uuidString
        let names = promise.friends.filter { friendIds?.contains($0.id) ?? ($0.state == "open") }.map(\.shortName)
        await save("Keep", hiding: promise.id) { [api] in
            await PromiseCalls.keep(api, id: promise.id, actionId: actionId, friendIds: friendIds)
        } then: { [weak self] kept in
            guard let self else { return }
            let done: Pill.Kind =
                promise.isForYourself
                ? .done(nil, promise.text, stars: kept.stars, keptYourWord: kept.keptYourWord)
                : .done(
                    promise.countsAs, PromiseItem.joined(names), stars: kept.stars, keptYourWord: kept.keptYourWord)
            self.show(done, undo: Undo(bubbleId: promise.id, changeId: kept.changeId))
        }
    }

    /// Undo on the pill.
    func undo(_ change: Undo) async {
        pill = nil
        await save("Undo", hiding: nil) { [api] in
            await PromiseCalls.undo(api, id: change.bubbleId, changeId: change.changeId)
        } then: { _ in
        }
    }

    /// "Couldn't save · Try again".
    func tryAgain() async {
        guard let retry else { return }
        self.retry = nil
        pill = nil
        await retry()
    }

    /// Sends one save. The bubble `hiding` leaves Today at once; once saved, `then` shows its pill and Today is read
    /// again. If the server says no, Today is read again (it knows best) and the pill says why. If it never answers,
    /// the board goes back as it was, with "Couldn't save · Try again", which resends the very same save.
    @discardableResult
    private func save<Value: Sendable>(
        _ name: String, hiding: String?, _ attempt: @escaping @Sendable () async -> Saving.Answer<Value>,
        then: @escaping (Value) -> Void
    ) async -> Bool {
        let before = result
        if let hiding, let board { result = .loaded(board.hiding(hiding)) }
        pill = nil
        switch await Saving.send(name, pause: retryPause, clock: clock, attempt) {
        case .saved(let value):
            then(value)
            await load()
            return true
        case .refused(let reason):
            await load()
            show(.note("Couldn't save that", detail: Self.why(reason)))
            return false
        case .failed:
            result = before
            retry = { [weak self] in
                await self?.save(name, hiding: hiding, attempt, then: then)
            }
            show(.couldntSave)
            return false
        }
    }

    /// The server's reason, in words.
    private static func why(_ reason: String) -> String? {
        switch reason {
        case "not_open": "It was already answered."
        case "too_late": "Too late to undo."
        case "not_its_day": "That's only for its day."
        default: nil
        }
    }
}

extension TodayBoard {
    /// The board without one bubble: answered, it leaves at once.
    func hiding(_ id: String) -> TodayBoard {
        TodayBoard(
            hasFriends: hasFriends,
            days: days.map { day in
                Day(
                    date: day.date, name: day.name, open: day.open.filter { $0.id != id }, faces: day.faces,
                    done: day.done, total: day.total)
            })
    }
}
