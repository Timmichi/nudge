import NudgeUI
import SwiftUI
import Testing
import UIKit

/// A field row on a sheet (frame `Sheet/rhythm-nudge`): its link on the right is never cut short.
@MainActor
struct FieldRowTests {
    private func height(_ view: some View, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 1000)).height
    }

    // Break: the value taking the room first again, so "Fixed" shows as "Fixe…" (Tim, 2026-12-14). Then the value
    // stays on one line and the row stays one line tall (50 pt; two lines are about 55).
    @Test func aLongValueWrapsRatherThanCuttingTheLink() {
        let row = FieldRow(systemImage: "calendar", value: "Due tonight, from your rhythm", trailing: .link("Fixed"))
        let oneLine = height(FieldRow(systemImage: "calendar", value: "Today", trailing: .link("Fixed")), width: 300)
        #expect(height(row, width: 300) > oneLine + 4)
    }

    // Break: the link beside the value at the largest text, which leaves so little room that "today" breaks inside the
    // word. Under it, the link adds a line and no more.
    @Test func theLargestTextPutsTheLinkUnderTheValue() {
        func tall(_ value: String, _ trailing: FieldRow.Trailing) -> CGFloat {
            let row = FieldRow(systemImage: "calendar", value: value, trailing: trailing)
            return height(row.dynamicTypeSize(.accessibility5), width: 300)
        }
        let due = "Due today, Fri, Dec 25"
        #expect(tall(due, .link("Change")) < tall(due, .none) + tall("Today", .none))
    }
}
