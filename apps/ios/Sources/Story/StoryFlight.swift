import Foundation
import NudgeUI

/// The way to Earth (specs/019-first-setup, screen 2): where everything is on the stage at each moment. It takes 5.2
/// seconds, and a tap hurries it along.
struct StoryFlight {
    struct Planet {
        let look: StoryPlanet
        let width: CGFloat
        let y: CGFloat
        let line: String
    }

    static let planets = [
        Planet(look: .ice, width: 250, y: 340, line: "Not from here."),
        Planet(look: .jungle, width: 270, y: 430, line: "Not from here."),
        Planet(look: .desert, width: 240, y: 350, line: "Not from here."),
        Planet(look: .earth, width: 300, y: 400, line: "There."),
    ]
    /// Where the ship and the light wait on screen 1, before it starts.
    static let shipWaits = StorySpot(180, 734, size: 0.72), lightWaits = StorySpot(300, 330, size: 0.5)
    /// The middle of the stage, where a planet is when the light has led past it.
    private static let middle: CGFloat = 196, gap: CGFloat = 340
    private static let way = gap * CGFloat(planets.count)
    private static let seconds = 5.2, hurriedSeconds = 0.9

    private let start: Date
    /// With Reduce Motion: a still picture for each line, with nothing gliding in between.
    private let isStill: Bool
    private var hurriedAt: Date?

    init(start: Date, isStill: Bool = false) {
        self.start = start
        self.isStill = isStill
    }

    /// Already at Earth.
    static let over = StoryFlight(start: .distantPast)

    mutating func hurry(at now: Date) {
        if hurriedAt == nil { hurriedAt = now }
    }

    /// How much of the time has gone, 0 to 1.
    private func time(at now: Date) -> CGFloat {
        let calm = min(now, hurriedAt ?? now).timeIntervalSince(start) / Self.seconds
        let fast = hurriedAt.map { max(0, now.timeIntervalSince($0)) / Self.hurriedSeconds } ?? 0
        return min(1, max(0, calm + fast))
    }

    func isOver(at now: Date) -> Bool { time(at: now) == 1 }

    /// How far along the way: slowly off, slowly there.
    private func gone(at now: Date) -> CGFloat {
        let time = time(at: now)
        let gone = Self.way * (time < 0.5 ? 2 * time * time : 1 - 2 * (1 - time) * (1 - time))
        return isStill ? CGFloat(planetsReached(gone)) * Self.gap : gone
    }

    /// How many planets it has come near, counting from just before each one.
    private func planetsReached(_ gone: CGFloat) -> Int { Int((gone / Self.gap + 0.25).rounded(.down)) }

    /// The ship and the light glide from where they waited, over the first 0.9 seconds.
    private func offTheGround(at now: Date) -> CGFloat {
        let share = isStill ? 1 : min(1, max(0, now.timeIntervalSince(start) / 0.9))
        return 1 - (1 - share) * (1 - share) * (1 - share)
    }

    func ship(at now: Date) -> StorySpot {
        Self.shipWaits.moved(
            offTheGround(at: now), to: StorySpot(150, 800 - 60 * gone(at: now) / Self.way, size: 0.6))
    }

    /// It leads the ship, then settles on Earth.
    func light(at now: Date) -> StorySpot {
        let close = min(1, max(0, (gone(at: now) - Self.gap * 3) / Self.gap))
        return Self.lightWaits.moved(
            offTheGround(at: now), to: StorySpot(352 - 156 * close, 560 - 160 * close, size: 0.4 + 1.1 * close))
    }

    func x(ofPlanet index: Int, at now: Date) -> CGFloat {
        Self.middle + CGFloat(index + 1) * Self.gap - gone(at: now)
    }

    /// The sky slides by, slower than the planets.
    func pan(at now: Date) -> CGFloat { 0.04 - 0.08 * gone(at: now) / Self.way }

    /// Said as each planet comes near.
    func line(at now: Date) -> String {
        let near = planetsReached(gone(at: now))
        return near == 0 ? "Follow it." : Self.planets[near - 1].line
    }
}
