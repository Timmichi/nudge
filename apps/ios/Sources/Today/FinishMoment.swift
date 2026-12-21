import Foundation
import NudgeUI
import Observation
import SwiftUI

/// Plays the moment over Today (frames `UpNext/check-in cleared · sheet gone`, `· flame`, `· chip drops in`,
/// `· still`, `· Reduce Motion`): a beat with the old number, then the flame rolls up with a glow, the chips drop in
/// and stay 4 s. Once the chips show, the server is told (POST /check-in/finished/seen), so a moment that never showed
/// can play later.
@MainActor @Observable final class FinishMoment {
    private(set) var playing: FinishedDay?
    private(set) var rolled = false
    private(set) var glow = false
    private(set) var chipsShown = false
    /// The day on the full screen, when it took the flame to a new colour (7, 30, 100, 365 days): it shows in place of
    /// the roll, and the chips come after its tap (`carryOn`).
    private(set) var milestone: FinishedDay?
    /// Days whose chips showed, or that a tap ended, since the app opened: the same one read again doesn't play twice.
    /// One cut short by leaving Today (another tab, a sheet) plays again from the start.
    private var played: Set<String> = []
    /// Counts each play and each end: a play whose count has moved on stops after its sleep.
    private var run = 0
    private let clock: any Clock<Duration>

    /// The beat after the sheet goes, the roll, and the chips' stay (the board's 0.3 s, 0.8 s, then 4 s).
    static let beat: Duration = .milliseconds(300)
    static let chipsAfter: Duration = .milliseconds(500)
    static let glowFor: Duration = .milliseconds(900)
    static let stays: Duration = .seconds(4)

    init(clock: any Clock<Duration> = ContinuousClock()) { self.clock = clock }

    /// The streak the header shows: the old number until the flame rolls, from the read that brings `waiting` on.
    func streak(header: Int, waiting: FinishedDay?) -> Int {
        if let playing { return playing.rolls && !rolled ? playing.streak.from : header }
        if let waiting, waiting.rolls, !played.contains(waiting.day) { return waiting.streak.from }
        return header
    }

    /// Plays `day` once; `shown` tells the server, once the chips are on screen.
    func play(_ day: FinishedDay, reduceMotion: Bool, shown: @escaping (String) -> Void) async {
        guard !played.contains(day.day) else { return }
        run += 1
        let this = run
        playing = day
        rolled = false
        // False once the task is cancelled (Today left: plays again later) or something else ended it.
        func waited(_ duration: Duration) async -> Bool {
            let slept = (try? await clock.sleep(for: duration)) != nil
            if !slept, run == this { stop() }
            return slept && run == this
        }
        if day.rolls, StreakMilestone.at(day.streak.to) {
            rolled = true
            // It opens on its own, dark: no slide up over Today.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { milestone = day }
            played.insert(day.day)
            shown(day.day)
            return
        }
        if reduceMotion {
            // The same end state, with no motion.
            rolled = true
            chipsShown = true
        } else {
            guard await waited(Self.beat) else { return }
            withAnimation(.snappy) {
                rolled = true
                glow = day.rolls
            }
            guard await waited(day.rolls ? Self.chipsAfter : .zero) else { return }
            withAnimation(NudgeMotion.pillIn) { chipsShown = true }
        }
        played.insert(day.day)
        shown(day.day)
        // The chips stay 4 s from when they show; the glow fades during them.
        var left = Self.stays
        if glow {
            let fade = Self.glowFor - Self.chipsAfter
            guard await waited(fade) else { return }
            withAnimation(.easeOut(duration: 0.5)) { glow = false }
            left -= fade
        }
        guard await waited(left) else { return }
        end()
    }

    /// The full screen's tap: it goes at once, and Today shows the new number and the chips, with no second
    /// animation, for their 4 s.
    func carryOn() {
        guard milestone != nil else { return }
        run += 1
        let this = run
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            milestone = nil
            chipsShown = true
        }
        Task {
            guard (try? await clock.sleep(for: Self.stays)) != nil, run == this else { return }
            end()
        }
    }

    /// The chips go, and the moment won't play again: after their 4 s, or on a tap or scroll on Today.
    func end() {
        if let playing { played.insert(playing.day) }
        stop()
    }

    private func stop() {
        run += 1
        if milestone != nil {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { milestone = nil }
        }
        withAnimation(NudgeMotion.pillOut) {
            chipsShown = false
            glow = false
        }
        playing = nil
        rolled = true
    }
}
