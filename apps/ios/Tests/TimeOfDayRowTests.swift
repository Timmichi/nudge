import NudgeUI
import SwiftUI
import Testing
import UIKit

/// How a promise's "Time of day" question (specs/012-reminders, point 7) sits on the card and reads aloud.
@MainActor struct TimeOfDayRowTests {
    private func row(
        _ picked: TimeOfDayRow.Picked?, _ reminder: ReminderLine, passed: Set<DayPart> = [], off: Bool = false,
        pick: @escaping (DayPart) -> Void = { _ in }, change: @escaping () -> Void = {}
    ) -> TimeOfDayRow {
        TimeOfDayRow(
            picked: picked, passed: passed, reminder: reminder, notificationsOff: off, pick: pick, pickTime: {},
            change: change)
    }

    // Break: a tap on a choice moving the rows under it: Change taking room only once it shows, the picked pill's edge
    // adding to its height, or two reminders taking a second line that nothing kept.
    @Test(arguments: [DynamicTypeSize.large, .accessibility3], [false, true])
    func aTapMovesNothing(_ size: DynamicTypeSize, _ off: Bool) {
        func height(_ row: TimeOfDayRow) -> CGFloat {
            UIHostingController(rootView: row.dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: 354, height: 2000)).height
        }
        let two = "Reminds you Sat, Jan 2 at 9 AM, and at 5 PM on the day"
        for longest in ["Reminds you at 5 PM", two] {
            let empty = height(
                row(nil, .init("No reminder", isOn: false, canChange: false, longest: longest), off: off))
            #expect(height(row(.part(.evening), .init(longest, isOn: true, longest: longest), off: off)) == empty)
            #expect(
                height(row(.time("7 PM"), .init("Reminds you at 6 PM", isOn: true, longest: longest), off: off))
                    == empty)
        }
    }

    // Break: VoiceOver not saying which choice is picked, letting a passed part be picked, or reading a Change that
    // does nothing.
    @Test func voiceOverReadsTheChoices() async throws {
        var picked: [DayPart] = []
        var changed = 0
        let screen = row(
            .part(.evening), .init("Reminds you at 5 PM", isOn: true), passed: [.morning], pick: { picked.append($0) },
            change: { changed += 1 })
        try await VoiceOver.onScreen(screen) { view in
            let evening = try await VoiceOver.find("Evening", in: view)
            #expect(evening.accessibilityTraits.contains(.selected))
            #expect(evening.accessibilityActivate())
            let afternoon = try await VoiceOver.find("Afternoon", in: view)
            #expect(!afternoon.accessibilityTraits.contains(.selected))
            let morning = try await VoiceOver.find("Morning", in: view)
            #expect(morning.accessibilityTraits.contains(.notEnabled))
            #expect(try await VoiceOver.find("Reminds you at 5 PM", in: view).accessibilityActivate())
            #expect(
                VoiceOver.read(in: view) == [
                    "Time of day, Optional", "Morning", "Afternoon", "Evening", "Pick a time", "Reminds you at 5 PM",
                ])
        }
        #expect(picked == [.evening])
        #expect(changed == 1)
    }
}
