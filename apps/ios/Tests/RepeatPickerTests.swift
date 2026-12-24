import SwiftUI
import Testing
import UIKit

@testable import NudgeUI

/// What a tap in the "How it repeats" tray picks (spec 016, rule 1).
@MainActor
struct RepeatPickerTests {
    // Break: a choice that takes today's day, not the card's, or counts Sunday as 7, which the server refuses.
    @Test func eachChoiceTakesItsDayFromTheCard() {
        // A card for Sunday, December 27.
        let picks = RepeatPicker.Choice.allCases.map { $0.pick(from: nil, day: "2026-12-27") }
        #expect(
            picks == [
                nil, RepeatPick(every: .day), RepeatPick(every: .week, weekdays: [1, 2, 3, 4, 5]),
                RepeatPick(every: .week, weekdays: [0]), RepeatPick(every: .week, interval: 2, weekdays: [0]),
                RepeatPick(every: .month, monthDay: 27), RepeatPick(every: .week, weekdays: [0]),
            ])
    }

    // Break: Every month keeping the 22nd once the card moves to the 25th, or every 31st turning into every 28th.
    @Test func everyMonthFollowsTheCardsDate() {
        let every = { (monthDay: Int, day: String) in
            RepeatPicker.Choice.everyMonth.pick(from: RepeatPick(every: .month, monthDay: monthDay), day: day)?.monthDay
        }
        #expect(every(22, "2026-12-25") == 25)
        #expect(every(31, "2027-02-28") == 31)
    }

    // Break: a saved repeat opening on the wrong pill, so ✓ would seem to change it.
    @Test(arguments: [
        ([1, 3, 5], 1, RepeatPicker.Choice.custom), ([1, 2, 3, 4, 5], 1, .weekdays), ([1, 2, 3, 4, 5], 2, .custom),
        ([2], 1, .everyWeek), ([2], 2, .everyTwoWeeks), ([4], 1, .custom),
    ])
    func aSavedWeekLightsItsPill(weekdays: [Int], interval: Int, pill: RepeatPicker.Choice) {
        let pick = RepeatPick(every: .week, interval: interval, weekdays: weekdays)
        // A card for Tuesday, December 22.
        #expect(RepeatPicker.Choice(pick, day: "2026-12-22") == pill)
    }

    // Break: Custom left with no day, which the server refuses.
    @Test func customKeepsItsLastDay() {
        var pick = RepeatPick(every: .week, weekdays: [1, 3])
        pick.toggle(5)
        #expect(pick.weekdays == [1, 3, 5])
        for weekday in [5, 1, 3] { pick.toggle(weekday) }
        #expect(pick.weekdays == [3])
    }

    // Break: a page as tall as what it shows, so the tray jumps as you go from one to another, pick Never, or as the
    // server's sentence goes from one line to two.
    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func everyPageIsOneHeight(typeSize: DynamicTypeSize) {
        let height = { (page: RepeatPicker.Page, pick: RepeatPick?, sentence: String?) in
            let picker = RepeatPicker(
                page: page, pick: pick, day: "2026-12-22", first: "2026-12-23", sentence: sentence, change: { _ in },
                show: { _ in }
            ).dynamicTypeSize(typeSize)
            return UIHostingController(rootView: picker).sizeThatFits(in: CGSize(width: 354, height: 5000)).height
        }
        let week = RepeatPick(every: .week, weekdays: [1, 3, 5])
        let tall = height(.howOften, nil, nil)
        #expect(height(.howOften, week, "Pings at 9 AM every day.") == tall)
        #expect(height(.custom, week, "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23.") == tall)
        #expect(height(.ends, week, "Pings at 9 AM every day.") == tall)
    }
}
