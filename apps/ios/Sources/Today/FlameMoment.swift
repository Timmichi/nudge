import NudgeUI
import Observation
import SwiftUI

/// The flame going up on Today (specs/008-stars-streak, "Screens"): the header holds the number you last saw until
/// Today shows with nothing over it, then rolls up with a glow. On a colour day (7, 30, 100, 365) the full screen plays
/// in place of the roll. Once it has shown, the server is told (POST /streak/seen), so it plays once.
@MainActor @Observable final class FlameMoment {
    /// The last one shown since the app opened: Today read again before the server has heard doesn't play it twice.
    private(set) var shown: Flame.WentUp?
    private(set) var glow = false
    /// The colour day on the full screen now.
    private(set) var milestone: Int?
    private let clock: any Clock<Duration>

    static let beat: Duration = .milliseconds(300)
    static let glowFor: Duration = .milliseconds(900)

    init(clock: any Clock<Duration> = ContinuousClock()) { self.clock = clock }

    /// The number the header shows: the old one until the flame has rolled.
    func days(_ board: TodayBoard) -> Int {
        guard let wentUp = board.flame?.wentUp, wentUp != shown else { return board.streak }
        return wentUp.from
    }

    /// Plays `wentUp` once; `seen` tells the server. Cancelled before the roll (Today left, a sheet opened), it plays
    /// later from the start.
    func play(_ wentUp: Flame.WentUp, reduceMotion: Bool, seen: () -> Void) async {
        guard wentUp != shown else { return }
        if let day = wentUp.milestone {
            // It opens on its own, dark: no slide up over Today.
            Self.still {
                milestone = day
                shown = wentUp
            }
            seen()
            return
        }
        if reduceMotion {
            shown = wentUp
            seen()
            return
        }
        guard (try? await clock.sleep(for: Self.beat)) != nil else { return }
        withAnimation(.snappy) {
            shown = wentUp
            glow = true
        }
        seen()
        // Cut short, the glow fades at once.
        try? await clock.sleep(for: Self.glowFor)
        withAnimation(.easeOut(duration: 0.5)) { glow = false }
    }

    /// A tap on the full screen: Today is there at once, with the new number.
    func carryOn() { Self.still { milestone = nil } }

    /// A full screen opens and closes at once, with no slide over Today.
    static func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}
