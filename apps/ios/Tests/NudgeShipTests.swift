import SwiftUI
import Testing

@testable import NudgeUI

@MainActor struct NudgeShipTests {
    private let ship = StorySpot(290, 700, size: 0.4)
    private let landing = StorySpot(196, 722)

    /// Spec 019, "Nudge and the light": straight up, clear of the hull, and only then forward. Break: Nudge drifts sideways while the
    /// hull is still in front of it, so it slides through the UFO.
    @Test func nudgeRisesStraightUpBeforeItComesForward() {
        let up = 0.56 / NudgeShip.hopTime
        for share in stride(from: 0, to: up, by: 0.02) {
            #expect(NudgeShip.nudge(at: share, from: ship, to: landing).x == ship.x)
        }
        #expect(
            NudgeShip.nudge(at: up, from: ship, to: landing).y < NudgeShip.nudge(at: 0, from: ship, to: landing).y - 85)
    }

    /// Break: Nudge stops short of the spot it stands on afterwards, and jumps there.
    @Test func nudgeLandsOnItsSpot() {
        let end = NudgeShip.nudge(at: 1, from: ship, to: landing)
        #expect(abs(end.x - landing.x) < 0.01 && abs(end.y - landing.y) < 0.01 && abs(end.size - landing.size) < 0.001)
    }

    /// Break: a gap where one part of the hop hands over to the next, seen as a jump.
    @Test func theHopNeverJumps() {
        var last = NudgeShip.nudge(at: 0, from: ship, to: landing)
        for step in 1...240 {
            let now = NudgeShip.nudge(at: CGFloat(step) / 240, from: ship, to: landing)
            #expect(abs(now.x - last.x) < 6 && abs(now.y - last.y) < 6)
            last = now
        }
    }
}

extension NudgeUISnapshotTests {
    /// Break: Nudge's antennae poke through the glass, it sits in front of the hull, or the light or a bubble goes missing.
    @Test func storyScene() async throws {
        // Small and without the paintings: a bigger picture would be over the repo's 200 KB.
        let scene = StoryStage {
            StoryLight(size: 1.5).centred(at: .init(70, 640))
            SoapBubble(size: 64).centred(at: .init(330, 640))
            NudgeShip(at: .init(196, 830, size: 0.42), landing: .init(196, 722), out: 0, rest: .listen)
        }
        try await assertSnapshot(scene.frame(height: 290).background(StoryColor.ink), named: "story-scene", .light)
    }
}
