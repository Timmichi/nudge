import SwiftUI
import Testing

@testable import Nudge

/// Leaving a tab leaves nothing of it open in the frame. Break: the reminders tray, or a hold's hidden row, still there
/// when you come back to Today (from code review).
@MainActor
struct ChromeStateTests {
    @Test func anotherTabClosesTheTrayAndBringsTheRowBack() {
        let chrome = ChromeState()
        chrome.trayOpen = true
        chrome.staged = true
        chrome.select(.friends)
        chrome.select(.today)
        #expect(!chrome.trayOpen)
        #expect(!chrome.staged)
    }

    /// spec 009, "A tap outside": with words typed, search keeps them and the field and only puts the keyboard away;
    /// with none, it folds back into its button. Break: a tap outside throwing away what was typed, or leaving empty
    /// search open.
    @Test func aTapOutsideKeepsSearchOnlyWithWordsTyped() {
        let chrome = ChromeState()
        chrome.select(.friends)
        chrome.searchOpen = true
        chrome.searchTyping = true
        chrome.searchText = "No"
        #expect(!chrome.closesOnTapOutside)
        chrome.tappedOutside()
        #expect(chrome.searchOpen && chrome.searchText == "No" && !chrome.searchTyping)

        chrome.searchText = ""
        #expect(chrome.closesOnTapOutside)
        chrome.tappedOutside()
        #expect(!chrome.searchOpen)
    }

    /// Tim, 2026-12-21: tapping Undo with the reminders tray open closed the tray, and the Undo never happened. A tap
    /// on a pill isn't outside; one beside it, on the page, still is. Break: the area over the page covering the pills
    /// again, or a pill's hole landing in the wrong place once the page has moved (the drawer open).
    @Test func aTapOnAPillIsNotOutside() {
        let page = CGRect(x: 0, y: 0, width: 402, height: 874)
        let undoPill = CGRect(x: 60, y: 180, width: 280, height: 34)
        let area = TapOutsideArea(toasts: [undoPill], origin: .zero).path(in: page)
        #expect(!area.contains(CGPoint(x: 300, y: 197), eoFill: true), "The pill's Undo should get the tap")
        #expect(area.contains(CGPoint(x: 200, y: 400), eoFill: true), "A bubble's spot should still close the tray")

        // The page slid 280 pt right for the drawer: the pill moved with it.
        let moved = TapOutsideArea(toasts: [undoPill.offsetBy(dx: 280, dy: 0)], origin: CGPoint(x: 280, y: 0))
            .path(in: page)
        #expect(!moved.contains(CGPoint(x: 300, y: 197), eoFill: true))

        // One pill fading out while the next slides into its place (from /code-review): where they overlap is still a
        // pill.
        let next = undoPill.offsetBy(dx: 20, dy: 4)
        let both = TapOutsideArea(toasts: [undoPill, next], origin: .zero).path(in: page)
        #expect(!both.contains(CGPoint(x: 300, y: 197), eoFill: true), "Undo should get the tap mid-handover")
    }
}
