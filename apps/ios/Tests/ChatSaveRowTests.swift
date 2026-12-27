import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// A chat card at the accessibility text sizes, where no words are cut, and at the normal ones, where every row keeps one
/// height (spec 010, "Changing a card by hand").
@MainActor
struct ChatCardTextSizeTests {
    private func height(_ view: some View, _ size: DynamicTypeSize) -> CGFloat {
        UIHostingController(rootView: view.dynamicTypeSize(size))
            .sizeThatFits(in: CGSize(width: 330, height: 5000)).height
    }

    private func card(
        _ eyebrow: String = "New note", what: String? = "Tea", who: String = "Sam", saved: Bool = false
    ) -> some View {
        ChatCard(eyebrow: eyebrow) {
            ChatPromiseFields(
                what: what, details: "", who: who, day: "Fri", time: nil, countsAs: .call,
                reminder: ReminderLine("No reminder", isOn: false, canChange: false), saved: saved
            ) { _ in }
        } footer: {
        }
    }

    /// Break: "Change" and "Optional" taking their lines with them once saved, so the chat under the card jumps up.
    @Test(arguments: [DynamicTypeSize.large, .accessibility1, .accessibility3, .accessibility5])
    func aSavedCardKeepsItsHeight(_ size: DynamicTypeSize) {
        #expect(height(card(saved: true), size) == height(card(), size))
    }

    /// Break: "Dinner with N…", "NEW PRO…" or a friend's name cut to "…" at the largest text; or, at the normal sizes, a
    /// long one making the card taller, so it moves as you change it.
    @Test func longWordsWrapOnlyAtTheAccessibilitySizes() {
        let long = [
            card("New promise · Christopher"), card(what: "Dinner with Noah at Lucia's on the corner"),
            card(who: "Christopher, Noah & Priya"),
        ]
        for long in long {
            #expect(height(long, .accessibility5) > height(card(), .accessibility5) + 40)
            #expect(height(long, .xxxLarge) == height(card(), .xxxLarge))
        }
    }

    /// Break: "Needed" keeping its place beside the question, which leaves the question one letter and "…".
    @Test func theLinkGoesUnderWordsItDoesntFitBeside() {
        func row(_ value: String, _ trailing: FieldRow.Trailing) -> CGFloat {
            height(FieldRow(systemImage: "calendar", value: value, trailing: trailing, oneLine: true), .accessibility5)
        }
        #expect(row("Which day?", .link("Needed")) > row("Which day?", .none) + 40)
        #expect(row("Sam", .none) == row("Which day?", .none))
    }
}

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

    /// Break: "Promi" with "se it" under it, squeezed beside Not now; or Not now making the card shorter.
    @Test(arguments: [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5])
    func notNowGetsItsOwnLineAtTheAccessibilitySizes(_ size: DynamicTypeSize) {
        func tall(_ view: some View) -> CGFloat {
            UIHostingController(rootView: view.dynamicTypeSize(size))
                .sizeThatFits(in: CGSize(width: 310, height: 2000)).height
        }
        let both = tall(ChatOfferButtons("Promise it", notNow: false, onSave: {}, onNotNow: {}))
        let save = tall(NudgeButton("Promise it", systemImage: "checkmark") {})
        #expect(both == save + NudgeSpace.s + tall(NudgeButton("Not now", kind: .soft) {}))
        #expect(height(problem: nil, notNow: true, size: size) == height(problem: nil, size: size))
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
