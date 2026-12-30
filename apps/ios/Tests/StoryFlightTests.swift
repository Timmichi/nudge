import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Spec 019, screen 2: "Follow it." Three planets go by ("Not from here."), then Earth ("There.").
struct StoryFlightTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private func after(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// Break: a planet is skipped, or its line shows over the wrong one.
    @Test func eachLineIsSaidAsItsPlanetGoesBy() {
        let flight = StoryFlight(start: start)
        #expect(flight.line(at: start) == "Follow it.")
        for (index, planet) in StoryFlight.planets.enumerated() {
            let moments = stride(from: 0, through: 5.2, by: 0.01).map(after)
            let nearest = moments.min {
                abs(flight.x(ofPlanet: index, at: $0) - 196) < abs(flight.x(ofPlanet: index, at: $1) - 196)
            }
            #expect(flight.line(at: nearest!) == planet.line)
        }
        #expect(flight.line(at: after(5.2)) == "There.")
    }

    /// "Reduce Motion shows still pictures with the same words." Break: a line is left out, or a planet glides by.
    @Test func withReduceMotionEachLineHasAStillPicture() {
        let flight = StoryFlight(start: start, isStill: true)
        var lines: [String] = []
        var pictures: [CGFloat] = []
        for moment in stride(from: 0, through: 5.2, by: 0.01).map(after) {
            let picture = flight.x(ofPlanet: 3, at: moment)
            guard picture != pictures.last else { continue }
            pictures.append(picture)
            lines.append(flight.line(at: moment))
        }
        #expect(lines == ["Follow it.", "Not from here.", "Not from here.", "Not from here.", "There."])
        #expect(pictures.last == 196)
    }

    /// Break: the light stops beside Earth, so "Tap the light" points at the wrong place.
    @Test func theLightEndsInTheMiddleOfEarth() {
        let flight = StoryFlight(start: start)
        let end = after(5.2)
        #expect(flight.isOver(at: end))
        #expect(flight.light(at: end) == StorySpot(196, 400, size: 1.5))
        #expect(flight.x(ofPlanet: 3, at: end) == 196)
    }

    /// Break: the ship or the light jumps as you tap the light on screen 1.
    @Test func itStartsWhereTheyWaited() {
        let flight = StoryFlight(start: start)
        #expect(flight.ship(at: start) == StoryFlight.shipWaits)
        #expect(flight.light(at: start) == StoryFlight.lightWaits)
    }

    /// Break: a tap doesn't hurry it, a second tap starts it over, or it jumps.
    @Test func aTapHurriesItWithoutAJump() {
        var flight = StoryFlight(start: start)
        let before = flight.ship(at: after(2))
        flight.hurry(at: after(2))
        #expect(flight.ship(at: after(2)) == before)
        flight.hurry(at: after(2.3))
        #expect(!flight.isOver(at: after(2.4)))
        #expect(flight.isOver(at: after(2.6)))
    }
}
