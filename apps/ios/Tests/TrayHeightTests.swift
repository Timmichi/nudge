import NudgeUI
import SwiftUI
import Testing
import UIKit

/// How tall the reminders tray is (specs/012-reminders, the four rows): it stops under the pill's place, and its rows get
/// what its other lines leave.
@MainActor struct TrayHeightTests {
    /// Room for four rows: 55 each, a row's 54 and 1 to spare, with 8 between them. And one with the gap under it.
    private let fourRows: CGFloat = 244
    private let step: CGFloat = 63

    private func height(left: Int = 0, done: Int = 0, notificationsOff: Bool = false, most: CGFloat? = nil) -> CGFloat {
        let tray = ReminderTray(
            count: left, done: done, notificationsOff: notificationsOff, add: {}, onClose: {}, rowsShown: 4,
            rows: {
                ForEach(0..<(left + done), id: \.self) { _ in
                    ReminderRow(what: "Buy milk", due: "Due today", who: "Just me", person: nil, tick: {})
                }
            })
        return UIHostingController(rootView: tray.environment(\.reminderTrayMost, most).dynamicTypeSize(.large))
            .sizeThatFits(in: CGSize(width: 402, height: 2000)).height
    }

    /// Where there's room it is as tall as before: its rows, up to four of them, done ones too. Break: a limit that cuts
    /// rows that fit.
    @Test func withRoomFourRowsShow() {
        let others = height(left: 1) - 54
        #expect(abs(height(left: 3) - others - 3 * 54 - 2 * 8) < 1)
        #expect(abs(height(left: 12) - others - fourRows) < 1)
        #expect(height(done: 12) - height(done: 1) == height(left: 12) - height(left: 1))
        for left in [2, 4, 12] {
            #expect(height(left: left, most: height(left: left) + 1) == height(left: left))
        }
    }

    /// Break: the tray growing past the pill's place, with "Notifications are off" on top of its rows or without.
    @Test(arguments: [false, true]) func itStopsUnderThePillsPlace(notificationsOff: Bool) {
        let whole = height(left: 6, notificationsOff: notificationsOff)
        let others = whole - fourRows
        for most in stride(from: others + 85, to: whole, by: 3) {
            let tall = height(left: 6, notificationsOff: notificationsOff, most: most)
            #expect(tall <= most + 1)
            // The last row is cut between a quarter and three quarters down.
            let into = (tall - others).truncatingRemainder(dividingBy: step)
            #expect(into > 13 && into < 42, "\(tall - others) of rows under \(most)")
        }
    }

    /// With the largest text on a small phone. Break: a tray with no rows in it.
    @Test func aRowAndAHalfAlwaysShows() {
        let others = height(left: 6) - fourRows
        #expect(abs(height(left: 6, most: 60) - others - 82.5) < 1)
        // One reminder shows whole.
        #expect(height(left: 1, most: 60) == height(left: 1))
    }
}
