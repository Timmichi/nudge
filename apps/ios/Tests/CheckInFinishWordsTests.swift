import Foundation
import Testing

@testable import Nudge

/// The check-in sheet once every row is answered (specs/008-stars-streak, "Finishing the check-in"; frames
/// `Sheet/check-in · cleared` and `· all answered, not cleared`): "MONDAY ✓ CLEARED" in maroon on a day the server says
/// shows up, the calm missed words on a missed one, and the usual words on a quiet day.
@MainActor struct CheckInFinishWordsTests {
    private static let closes = Date(timeIntervalSince1970: 1_800_000_000)
    private static let callPriya = CheckInRow(
        day: "2026-12-14", bubbleId: "b1", friendId: "priya", title: "Call Priya", kind: .promise,
        answers: [.yes, .no], needsAnswer: true)
    private static let textNoah = CheckInRow(
        day: "2026-12-14", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
        answers: [.yes, .moveToToday], needsAnswer: true)

    /// Monday with Priya's and Noah's rows, both answered and saved; each answer says Monday comes to `standing`.
    private func answered(
        _ standing: CheckInStanding, streak: Int = 41, atRisk: Bool = false, tapping: CheckInAnswer = .yes
    ) async -> (CheckInStore, CheckInTests.Server) {
        let monday = CheckInDay(
            day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.textNoah], streakAtRisk: atRisk,
            streak: streak)
        let server = CheckInTests.Server([monday])
        let store = CheckInStore(source: server)
        await store.read()
        server.standing = standing
        store.pick(tapping, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        await store.saveNow()
        return (store, server)
    }

    private func note(_ store: CheckInStore) -> String { store.noteWords(severalDays: false, now: Self.closes) }

    // Break: the header staying "Monday · all answered" on a day that clears, or the note keeping the quiet words.
    @Test func aDayThatClearsSaysSo() async {
        let (store, _) = await answered(.showedUp)
        #expect(store.clears)
        #expect(store.eyebrow(today: "2026-12-15") == "Monday ✓ cleared")
        #expect(note(store) == "Monday is cleared. Your streak goes up when you go back to Today.")
    }

    // "A changed answer that breaks the day takes the header back." Break: the header kept from an earlier tap's
    // standing instead of the newest.
    @Test func aChangedAnswerThatBreaksTheDayTakesTheHeaderBack() async {
        let (store, server) = await answered(.showedUp)
        server.standing = .missed
        store.pick(.no, for: Self.callPriya)
        await store.saveNow()
        #expect(!store.clears)
        #expect(store.eyebrow(today: "2026-12-15") == "Monday · all answered")
        #expect(note(store) == "Monday counts as missed. Your 41-day streak is safe: clear today to keep it.")
    }

    // Break: the words promising a safe streak on a miss that ends it (the day before was missed too).
    @Test func aMissThatEndsTheStreakSaysSo() async {
        let (store, _) = await answered(.missed, atRisk: true, tapping: .no)
        #expect(note(store) == "Monday counts as missed, so your 41-day streak ends. Clear today to start a new one.")
    }

    // Break: "Your 0-day streak is safe" with no streak yet.
    @Test func aMissWithNoStreakSaysOnlyThat() async {
        let (store, _) = await answered(.missed, streak: 0, tapping: .no)
        #expect(note(store) == "Monday counts as missed.")
    }

    // Break: a quiet day (nothing done for anyone) called cleared, though the streak won't go up.
    @Test func aQuietDayKeepsTheUsualWords() async {
        let (store, _) = await answered(.quiet)
        #expect(!store.clears)
        #expect(store.eyebrow(today: "2026-12-15") == "Monday · all answered")
        #expect(note(store) == "All answered and saved. Friends' pips update when you go back to Today.")
    }

    // The haptic plays once, when the day clears. Break: the header flipping to ink and back to maroon while a changed
    // answer waits for Save or saves, which plays the soft haptic again; or the note saying the day is cleared while
    // the change isn't saved.
    @Test func aChangeNotSavedYetKeepsTheHeader() async {
        let (store, server) = await answered(.showedUp)
        server.holdTaps = 1
        store.pick(.moveToToday, for: Self.textNoah)
        #expect(store.clears && !store.done)
        #expect(note(store).hasPrefix("Your answers count once you tap Save."))
        store.save()
        while server.heldTaps.isEmpty { await Task.yield() }
        #expect(store.clears)
        server.heldTaps[0].resume()
        await store.finishSaving()
        #expect(store.clears && store.done)
    }

    // Break: "Monday ✓ cleared" beside a row that says "Couldn't save · Try again".
    @Test func notClearedBesideARowThatDidntSave() async {
        let (store, server) = await answered(.showedUp)
        server.tapsCome = .failed
        store.pick(.no, for: Self.callPriya)
        await store.saveNow()
        #expect(!store.clears)
    }

    // Break: the header turning maroon while a row still waits (the server says the day is open until then).
    @Test func notClearedUntilEveryRowIsAnswered() async {
        let monday = CheckInDay(
            day: "2026-12-14", closesAt: Self.closes, rows: [Self.callPriya, Self.textNoah], streak: 41)
        let server = CheckInTests.Server([monday])
        let store = CheckInStore(source: server)
        await store.read()
        server.standing = .open
        store.pick(.yes, for: Self.callPriya)
        await store.saveNow()
        #expect(!store.clears)
        #expect(store.eyebrow(today: "2026-12-15") == "Monday · 1 left")
    }
}
