import Foundation
import Testing

@testable import Nudge

/// The rhythm sheet's line above Save (specs/006-nudges "Screens" 5, decided 2026-12-13), from the server's choices.
/// Expected words are the board's: "Next due Sat Dec 19", "Monthly after your next catch-up" over "Still due Mon Dec
/// 21", "No rhythm nudges for Noah", and "Due Mon Dec 21 · no change" with Save dimmed.
@MainActor struct RhythmLineTests {
    // Noah, every 2 weeks, due Mon Dec 21.
    private func line(_ choice: RhythmChoice, nextRhythm: Int? = nil) -> RhythmLine.Words {
        RhythmLine.words(for: choice, rhythm: 14, nextRhythm: nextRhythm, name: "Noah")
    }

    // Break: a sooner choice described as waiting, or its date written the API's way ("2026-12-19").
    @Test func moreOftenSaysTheNewDueDay() {
        let weekly = RhythmChoice(rhythm: 7, dueOn: "2026-12-19", waitsForCatchUp: false)
        #expect(line(weekly) == .init(title: "Next due Sat Dec 19"))
    }

    // Break: a less often choice said as if it applied now, or without the due day that still holds.
    @Test func lessOftenWaitsForTheNextCatchUp() {
        let monthly = RhythmChoice(rhythm: 30, dueOn: "2026-12-21", waitsForCatchUp: true)
        #expect(line(monthly) == .init(title: "Monthly after your next catch-up", detail: "Still due Mon Dec 21"))
        let threeWeeks = RhythmChoice(rhythm: 21, dueOn: "2026-12-21", waitsForCatchUp: true)
        #expect(line(threeWeeks).title == "Every 21 days after your next catch-up")
    }

    // Break: No rhythm shown with a date, or the wrong friend's name.
    @Test func noRhythmSaysThereWillBeNoNudges() {
        let none = RhythmChoice(rhythm: nil, dueOn: nil, waitsForCatchUp: false)
        #expect(line(none) == .init(title: "No rhythm nudges for Noah", systemImage: "calendar.badge.minus"))
    }

    // Break: on a break (no due day for any choice), a rhythm described as No rhythm, or Save left on for the same.
    @Test func onABreakTheRhythmCountsFromItsEnd() {
        let weekly = RhythmChoice(rhythm: 7, dueOn: nil, waitsForCatchUp: false)
        #expect(line(weekly) == .init(title: "Weekly after your break"))
        let same = RhythmChoice(rhythm: 14, dueOn: nil, waitsForCatchUp: false)
        #expect(line(same) == .init(title: "Every 2 weeks · no change", noChange: true))
        let monthly = RhythmChoice(rhythm: 30, dueOn: nil, waitsForCatchUp: true)
        #expect(line(monthly) == .init(title: "Monthly after your next catch-up"))
    }

    // Break: Save left on for the rhythm already set, or for the one already waiting for the next catch-up.
    @Test func theRhythmAlreadySetChangesNothing() {
        let same = RhythmChoice(rhythm: 14, dueOn: "2026-12-21", waitsForCatchUp: false)
        #expect(line(same) == .init(title: "Due Mon Dec 21 · no change", noChange: true))
        let waiting = RhythmChoice(rhythm: 30, dueOn: "2026-12-21", waitsForCatchUp: true)
        #expect(line(waiting, nextRhythm: 30).noChange)
        // Going back to the running rhythm cancels the waiting one: a change.
        #expect(!line(same, nextRhythm: 30).noChange)
    }

    // Break: reading the choices from the wrong route, or dropping None (null) on the way.
    @Test func readsTheChoicesFromTheServer() async throws {
        let transport = StubTransport(
            json: #"{"choices":[{"rhythm":7,"dueOn":"2026-12-19","waitsForCatchUp":false},"#
                + #"{"rhythm":null,"dueOn":null,"waitsForCatchUp":false}]}"#)
        let store = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }))
        let choices = try #require(await store.rhythmChoices("f1"))
        #expect(transport.requests.first?.path == "/v1/friends/f1/rhythm-choices")
        #expect(
            choices == [
                RhythmChoice(rhythm: 7, dueOn: "2026-12-19", waitsForCatchUp: false),
                RhythmChoice(rhythm: nil, dueOn: nil, waitsForCatchUp: false),
            ])
    }
}
