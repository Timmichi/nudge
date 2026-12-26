import NudgeUI
import SwiftUI
import Testing
import UIKit

/// The day picker in a chat card's day tray (spec 010, "Changing a card by hand"; board "Exploring · editing a chat
/// card in place", 7b "Show month"), and which days it lets you pick.
@MainActor struct DayPickerLayoutTests {
    /// Tim's Fri Dec 18, with a card on Sun Dec 20 and plans on Sat 19, so the list under the month shows.
    private static let today = "2026-12-18"
    private static let plans: [String: [DayPicker.Plan]] = [
        "2026-12-19": [.init(id: "a", people: [.init(name: "Sam")], title: "Holiday party · 8 PM")]
    ]

    /// The tray as the chat shows it, over the bottom of a 402-point-wide screen `height` tall.
    private func trayHeight(onWeek: Bool, in height: CGFloat) -> CGFloat {
        let tray = PickerTray(
            title: "Changing the day", detail: "Was Sun, Dec 20", height: PickerTray<EmptyView>.keyboardHeight,
            cancel: {}, keep: {},
            picker: {
                DayPicker(
                    selection: .constant("2026-12-20"), today: Self.today, plans: Self.plans, startsOnWeek: onWeek)
            })
        return UIHostingController(rootView: tray).sizeThatFits(in: CGSize(width: 402, height: height)).height
    }

    /// The month (and the week) take their own height, the same on any screen, and never the whole screen: December
    /// 2026 starts on a Tuesday and ends on a Thursday, so its first and last weeks have blank days. Break: a blank day
    /// (or anything else in the tray) growing to fill the height it's offered, which spread the weeks down the whole
    /// screen with the list pinned to the bottom (Tim, 2026-12-18).
    @Test(arguments: [false, true])
    func trayTakesItsOwnHeight(onWeek: Bool) {
        let onPhone = trayHeight(onWeek: onWeek, in: 874)
        #expect(onPhone == trayHeight(onWeek: onWeek, in: 1200))
        #expect(onPhone < 874)
    }

    /// Any day from today on can be picked, whatever day the card is on; earlier days can't (spec 010: the New promise
    /// sheet's rules), with today the server's. Example: today Fri Dec 18, the card on Sat Dec 26. Break: the first
    /// pickable day becoming the card's day, or tomorrow, so the days between are faded. (In Tim's screenshot of
    /// 2026-12-18 the days up to the 26th were faded because the app had been moved ahead to the 26th with "+7 days"
    /// and "Next day": right for that today.)
    @Test func daysFromTodayOnCanBePicked() {
        #expect(!DayPicker.canPick("2026-12-17", today: Self.today))
        #expect(!DayPicker.canPick("2026-11-30", today: Self.today))
        for day in ["2026-12-18", "2026-12-19", "2026-12-25", "2026-12-26", "2027-01-04"] {
            #expect(DayPicker.canPick(day, today: Self.today), "\(day) should be pickable")
        }
    }

    /// A repeat holds reminder times from 7 days before its date to the day itself (specs/016-repeats, rule 7). Example:
    /// today Fri Dec 18, the date on Tue Jan 5. Break: a day it can't hold left open to a tap, and refused only after.
    @Test func onlyTheDaysGivenCanBePicked() {
        let days = "2026-12-29"..."2027-01-05"
        for day in ["2026-12-18", "2026-12-28", "2027-01-06"] {
            #expect(!DayPicker.canPick(day, today: Self.today, days: days), "\(day) should be faded")
        }
        for day in ["2026-12-29", "2027-01-05"] {
            #expect(DayPicker.canPick(day, today: Self.today, days: days), "\(day) should be pickable")
        }
    }
}
