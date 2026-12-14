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
}
