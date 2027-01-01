import NudgeUI
import SwiftUI
import Testing

/// The parts of a due friend's sheet, the last day's card, and the flame's own milestone (spec 008; board "Flame
/// rules, every step": Tap the due bubble, I did it earlier, The last day, Next morning).
extension NudgeUISnapshotTests {
    /// Break: a kind missing or worth its old stars, the alien, Try another idea, Text or Call gone, or a day without
    /// its date.
    @Test(arguments: [ColorScheme.light, .dark])
    func catchUpDue(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            CatchUpStates(.due), named: "catch-up-due-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the picked day or the picked kind looking like the others, or the line saying what it does to the flame
    /// gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func catchUpEarlier(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            CatchUpStates(.earlier), named: "catch-up-earlier-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a long name or a long suggestion cut short instead of wrapping.
    @Test func catchUpLong() async throws {
        try await assertSnapshot(CatchUpStates(.long), named: "catch-up-long", .light)
    }

    /// The tiles with Pray for them on, Counts as open on a card, and a promise that counts as one you turned off (spec
    /// 022). Break: Pray for them without its hands, planned ones in the past tense, a hidden one showing, or the hidden
    /// one the promise counts as missing.
    @Test(arguments: [ColorScheme.light, .dark])
    func waysToCatchUp(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            WaysToCatchUpStates(), named: "ways-to-catch-up-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: "Thought of them" or a kind's stars cut short at a large text size. Only that part of the sheet, so the picture stays
    /// under the 200 KB limit.
    @Test func catchUpLargeText() async throws {
        try await assertSnapshot(
            SheetGroup("What did you do?") {
                WhatYouDid(stars: [
                    .text: 10, .thinkOfThem: 10, .call: 20, .play: 20, .give: 40, .help: 40, .meetUp: 40,
                ]) { _ in }
            }, named: "catch-up-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: Text or Call cut short beside the other at a large text size, instead of one under the other.
    @Test func suggestionLargeText() async throws {
        try await assertSnapshot(
            SuggestedWords {
                Text("Ask about the new job")
            } another: {
                AnotherIdeaLabel()
            } reach: {
                TextOrCall(name: "Christopher-James", text: {}, call: {})
            }, named: "catch-up-suggestion-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: the alien beside words Nudge didn't say, or a gap left where it stood.
    @Test func suggestionYourOwnWords() async throws {
        try await assertSnapshot(
            SuggestedWords(fromNudge: false) {
                Text("Bring back the blue bowl")
            } another: {
                AnotherIdeaLabel()
            } reach: {
                TextOrCall(name: "Priya", text: {}, call: {})
            }, named: "catch-up-your-own-words", .light)
    }

    /// Break: "Text Leo" cut to "Text L…" because the two buttons fit the row together, but one needs more than its half.
    @Test func suggestionShortNameLargeText() async throws {
        try await assertSnapshot(
            SuggestedWords {
                Text("Ask how the offer went")
            } another: {
                AnotherIdeaLabel()
            } reach: {
                TextOrCall(name: "Leo", text: {}, call: {})
            }
            // The card's width on a 402-point iPhone: the two buttons fit side by side, but half is too narrow for "Text Leo".
            .frame(width: 354), named: "catch-up-suggestion-short-name", .light, typeSize: .accessibility1)
    }

    /// Break: the last day's card without who to catch up with, a long name cut short, or good news beside a grey flame.
    @Test(arguments: [ColorScheme.light, .dark])
    func flameNotes(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FlameNoteStates(), named: "flame-notes-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: "Monday cleared" or "days showing up" back on a flame that grows while nobody is late.
    @Test func flameMilestone() async throws {
        let small = 0.2
        try await assertSnapshot(
            StreakMilestone(days: 30, step: .after).frame(width: 402, height: 874)
                .scaleEffect(small).frame(width: 402 * small, height: 874 * small).environment(\.tabShown, false),
            named: "flame-milestone-30", .light)
    }
}
