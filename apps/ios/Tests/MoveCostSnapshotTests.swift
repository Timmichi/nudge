import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// The Day page's cost line for each case (specs/013-edit-in-place, "Moving the day", 2026-12-16), as it shows above
/// its button. Break: a case losing its icon or its words, the line turning a colour other than ink, or the words
/// cut off instead of wrapping.
@MainActor struct MoveCostSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func everyCostLine(_ scheme: ColorScheme) async throws {
        try await NudgeUISnapshotTests().assertSnapshot(
            MoveCostLineStates(), named: "move-cost-\(scheme == .dark ? "dark" : "light")", scheme)
    }
}

/// Basketball with Sam, first set for Fri Nov 27, today Tue Nov 24: every line the Day page can show.
private struct MoveCostLineStates: View {
    private static let today = "2026-11-24"

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xl) {
            ForEach(Array(Self.costs.enumerated()), id: \.offset) { _, cost in MoveCostLine(cost: cost) }
        }
    }

    private static var costs: [MoveCost] {
        let offered = MoveCost.Promise(
            day: "2026-11-27", firstDay: "2026-11-27", bonusOnOffer: true, bonusStars: 40, makesUp: false,
            undoBringsBonusBack: false)
        let moved = MoveCost.Promise(
            day: "2026-11-28", firstDay: "2026-11-27", bonusOnOffer: false, bonusStars: nil, makesUp: false,
            undoBringsBonusBack: false)
        let undoable = MoveCost.Promise(
            day: "2026-11-28", firstDay: "2026-11-27", bonusOnOffer: false, bonusStars: nil, makesUp: false,
            undoBringsBonusBack: true)
        return [
            MoveCost.of(offered, picked: "2026-11-29", today: today),
            MoveCost.of(offered, picked: today, today: today),
            MoveCost.of(moved, picked: today, today: today),
            MoveCost.of(moved, picked: "2026-11-27", today: today),
            MoveCost.of(undoable, picked: "2026-11-27", today: today),
        ].compactMap { $0 }
    }
}
