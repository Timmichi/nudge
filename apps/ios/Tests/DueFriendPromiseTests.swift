import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// "Catch up with Mom" can't be promised (specs/008-stars-streak, "Bubbles and what leaving one does").
@MainActor struct DueFriendPromiseTests {
    // "The due bubble itself can't be promised: what's due today can't be put off" (Tim, 2026-12-27). Break: days to
    // promise back on its sheet.
    @Test func theDueSheetOffersNoDayToPromise() async throws {
        let (store, _) = await WasThatItTests().store([], nudge: WasThatItTests.nudge("rhythm"))
        store.sheet = .nudge("nudge")
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            _ = try await VoiceOver.find("What did you do?", in: view)
            let read = VoiceOver.read(in: view)
            #expect(!read.contains { $0.localizedCaseInsensitiveContains("promise") || $0 == "Another day" })
        }
    }
}
