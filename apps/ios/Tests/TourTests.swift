import NudgeUI
import Testing

@testable import Nudge

/// What Nudge says on the tour, and what moves it on (specs/019-first-setup, "Screen 10").
struct TourTests {
    // Break: a step moves on before you've done it, or one of them can't be finished.
    @Test func eachStepWaitsForYouToDoIt() {
        var tour = Tour()
        #expect(tour.words().hasPrefix("Hold the bubble"))
        tour.dropped(on: .didIt)
        #expect(tour.words() == "Did it marks it done. Now swipe sideways to see tomorrow.")
        tour.showed(day: 1)
        #expect(tour.words() == "That's tomorrow. Swipe back to today.")
        tour.showed(day: 2)
        #expect(tour.words() == "That's a later day. Swipe back to today.")
        tour.showed(day: 0)
        #expect(tour.words().contains("reminders"))
        tour.closedReminders()
        #expect(tour.words() == "Stuck? Ask me here.")
        tour.asked()
        #expect(tour.step == .end)
    }

    // Break: looking around early (another day, the reminders, the ask bar) skips the bubble.
    @Test func lookingAroundFirstSkipsNothing() {
        var tour = Tour()
        tour.showed(day: 1)
        #expect(tour.words() == "That's tomorrow. Swipe back to today.")
        tour.showed(day: 0)
        tour.closedReminders()
        tour.asked()
        #expect(tour.words().hasPrefix("Hold the bubble"))
    }

    // Break: a tap says nothing, so someone who taps the bubble never learns to hold it.
    @Test func aTapSaysToHoldIt() {
        var tour = Tour()
        tour.tappedBubble()
        #expect(tour.words() == "Almost. Hold it for a moment, then drag it onto an action.")
    }

    // Break: Promise or Skip gets Did it's words, counts as done, or leaves you stuck; or a promise clears the bubble.
    @Test(arguments: [
        (HoldAction.promise, "Promise means you'll do it today.", true),
        (.skip, "Skip clears it, no hard feelings.", false),
    ])
    func anyActionCounts(action: HoldAction, says: String, stays: Bool) {
        var tour = Tour()
        tour.dropped(on: action)
        #expect(tour.words().hasPrefix(says))
        #expect(!tour.didIt)
        #expect(tour.showsBubble == stays)
    }

    // Break: with VoiceOver on it asks for a hold and a swipe, which VoiceOver takes for itself.
    @Test func voiceOverIsToldItsOwnWay() {
        var tour = Tour()
        #expect(tour.words(voiceOver: true).contains("double tap"))
        tour.dropped(on: .didIt)
        #expect(tour.words(voiceOver: true).hasSuffix("Now pick tomorrow in the row of days."))
    }
}
