import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// Why a card's save didn't go through, on the card (spec 010, "No jumping").
@MainActor
struct ChatSaveRowTests {
    private func height(problem: String?, notNow: Bool = false, size: DynamicTypeSize = .large) -> CGFloat {
        let card = ChatCard(eyebrow: "New promise · Noah") {
            Text("Dinner with Noah")
        } footer: {
            ChatSaveRow(problem: problem, save: "Promise it", onSave: {}, onNotNow: notNow ? nil : {}) {
                ChatOfferButtons("Promise it", notNow: notNow, onSave: {}, onNotNow: {})
            }
        }
        return UIHostingController(rootView: card.dynamicTypeSize(size))
            .sizeThatFits(in: CGSize(width: 343, height: 2000)).height
    }

    // Break: the words added under the button again, so the card grows and what's under it jumps.
    @Test(arguments: [ChatWords.alreadyPromised, ChatWords.couldntSave, ChatWords.todaysPageDeleted])
    func theCardKeepsItsSize(_ problem: String) {
        #expect(height(problem: problem) == height(problem: nil))
        #expect(height(problem: problem, notNow: true) == height(problem: nil, notNow: true))
    }

    /// At the largest text sizes the words get lines of their own, so the card grows.
    /// Break: the words squeezed beside the links and cut off.
    @Test func theLargestTextIsNotCutOff() {
        func tall(_ view: some View) -> CGFloat {
            UIHostingController(rootView: view.dynamicTypeSize(.accessibility3))
                .sizeThatFits(in: CGSize(width: 343, height: 2000)).height
        }
        let noFooter = tall(
            ChatCard(eyebrow: "New promise · Noah") {
                Text("Dinner with Noah")
            } footer: {
                Color.clear.frame(height: 0)
            })
        // The card's padding only makes the words' room narrower, and so taller, than this.
        let words = tall(Text(ChatWords.alreadyPromised).font(NudgeFont.rowStatus))
        #expect(height(problem: ChatWords.alreadyPromised, size: .accessibility3) > noFooter + words)
    }
}
