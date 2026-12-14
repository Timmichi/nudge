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
}
