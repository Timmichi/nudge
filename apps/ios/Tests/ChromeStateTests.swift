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

    /// Tim, 2026-12-22: with no Done over the keyboard, a tap on the page is how typing in the tray ends. It only puts
    /// the keyboard away (the tray saves what was typed) and leaves the tray open; the next tap closes it. Break: a tap
    /// outside closing the whole tray while a reminder's words are being typed.
    @Test func aTapOutsideWhileTypingInTheTrayKeepsItOpen() {
        let chrome = ChromeState()
        chrome.trayOpen = true
        chrome.trayTyping = true
        chrome.tappedOutside()
        #expect(chrome.trayOpen && !chrome.trayTyping)
        chrome.tappedOutside()
        #expect(!chrome.trayOpen)
    }

    /// spec 009, "A tap outside": the pill is in front only of an open tray that covers its place. Break: it in front at
    /// normal text, where Undo could lie on the tray's close button.
    @Test func thePillIsInFrontOnlyOfATrayThatCoversIt() {
        let chrome = ChromeState()
        chrome.trayOpen = true
        #expect(!chrome.pillInFront)
        chrome.trayCoversPill = true
        #expect(chrome.pillInFront)
        chrome.trayOpen = false
        #expect(!chrome.pillInFront)
        chrome.trayOpen = true
        chrome.select(.friends)
        #expect(!chrome.pillInFront)
    }

    /// Tim, 2026-12-26: a pill on Coming up and Friends sat too close to the filters. It keeps the same clear space under
    /// them however tall larger text makes them. Break: the pill at a fixed height again, over taller filters.
    @Test func aListsPillClearsItsFilters() {
        let chrome = ChromeState()
        chrome.filtersHeight = [.comingUp: 33, .friends: 149]
        #expect(chrome.pillTop(on: .comingUp) == 59)
        #expect(chrome.pillTop(on: .friends) == 175)
    }

    /// From the review on #1293: with words in Friends' search the filters go, and the pill stayed a row too low. Break:
    /// the pill keeping their room, not getting it back once search closes, or moving on Coming up, which keeps its own.
    @Test func aPillOnFriendsMovesUpWhileSearchHidesTheFilters() {
        let chrome = ChromeState()
        chrome.filtersHeight = [.comingUp: 33, .friends: 33]
        chrome.select(.friends)
        chrome.searchOpen = true
        #expect(chrome.pillTop(on: .friends) == 59)
        chrome.searchText = "Sam"
        #expect(chrome.pillTop(on: .friends) == 26)
        #expect(chrome.pillTop(on: .comingUp) == 59)
        chrome.closeSearch()
        #expect(chrome.pillTop(on: .friends) == 59)
        chrome.select(.comingUp)
        chrome.searchText = "Sam"
        #expect(chrome.pillTop(on: .comingUp) == 59)
        #expect(chrome.pillTop(on: .friends) == 59)
    }

    /// From /code-review: "Met up with ..." and another message can show on Friends together. Break: both at the same
    /// place, one over the other's Undo.
    @Test func aSecondPillOnFriendsRestsUnderTheDoneOne() {
        let chrome = ChromeState()
        chrome.filtersHeight = [.friends: 33]
        chrome.donePillHeight = 34
        #expect(chrome.pillTop(on: .friends) == 59)
        #expect(chrome.pillTop(on: .friends, underDone: true) == 101)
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

    /// Tim, 2026-12-22: Undo still closed the tray when tapped quickly. The pill slides down into place, and while it
    /// does it is higher than where it comes to rest. Until it has settled, the pill's part of the page reaches up as
    /// far as it slides (its own height and the room above it), so a tap on it mid-slide is a tap on the pill; the
    /// day strip above that is still outside, and once settled, only the pill is. Break: the part staying at the
    /// pill's resting place while it slides in, or reaching up over the strip and the header.
    @Test func aTapOnAPillStillSlidingInIsNotOutside() {
        let page = CGRect(x: 0, y: 0, width: 402, height: 874)
        let resting = CGRect(x: 60, y: 180, width: 280, height: 34)
        // Half way down its slide: 20 pt above where it comes to rest.
        let midSlide = CGPoint(x: 300, y: 177)
        let strip = CGPoint(x: 300, y: 130)
        let arriving = TapOutsideArea(
            toasts: [TapOutsideArea.pill(resting, above: 4, arriving: true)], origin: .zero
        ).path(in: page)
        #expect(!arriving.contains(midSlide, eoFill: true), "Undo mid-slide should get the tap")
        #expect(arriving.contains(strip, eoFill: true), "The day strip above should still close the tray")
        #expect(arriving.contains(CGPoint(x: 200, y: 400), eoFill: true), "Below the pill is still outside")

        let settled = TapOutsideArea(
            toasts: [TapOutsideArea.pill(resting, above: 4, arriving: false)], origin: .zero
        ).path(in: page)
        #expect(settled.contains(midSlide, eoFill: true), "Once it has settled, above it is outside again")
        #expect(!settled.contains(CGPoint(x: 300, y: 197), eoFill: true))
    }
}
