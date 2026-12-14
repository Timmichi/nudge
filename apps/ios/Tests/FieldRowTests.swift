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
}
