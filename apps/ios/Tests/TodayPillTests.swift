import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// Today's pill keeps its height whatever was typed (specs/009-app-chrome, "A tap outside").
@MainActor struct TodayPillTests {
    private func height(_ kind: TodayStore.Pill.Kind, undo: Bool = true, text: DynamicTypeSize = .large) -> CGFloat {
        let store = TodayStore(
            api: APIClient.make(config: appConfig(apiBaseURL: "https://api.example.com"), accessToken: { nil }))
        let undo = undo ? TodayStore.Undo(bubbleId: "r1", changeId: "c1") : nil
        let pill = TodayPill(pill: .init(id: "1", kind: kind, undo: undo, tab: .today), store: store)
        return UIHostingController(rootView: pill.dynamicTypeSize(text))
            .sizeThatFits(in: CGSize(width: 370, height: 2000)).height
    }

    /// Break: a long reminder's words wrapping under "Done", so its Undo sits lower, under the reminders tray. With no
    /// Undo ("Moved to Thu", or a save that took too long for one), the words themselves went under it.
    @Test func longWordsTakeOneLine() {
        let words = String(repeating: "Order a cake ", count: 10)
        for undo in [true, false] {
            let short = height(.note("Done", detail: "Cake"), undo: undo)
            #expect(height(.note("Done", detail: words), undo: undo) == short)
        }
        #expect(height(.couldntSaveChange(words)) == height(.couldntSaveChange("Cake")))
    }

    /// Break: the app's own line cut too, so with larger text "Deleted" stops saying where the reminder went.
    @Test func theAppsOwnSentenceShowsWhole() {
        let short = height(.note("Deleted", detail: "Cake"), text: .accessibility1)
        let whole = TodayStore.Pill.Kind.note("Deleted", detail: TodayStore.Pill.deletedTo, sentence: true)
        #expect(height(whole, text: .accessibility1) > short)
    }
}
