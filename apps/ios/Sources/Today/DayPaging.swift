import CoreGraphics
import Foundation

/// Moving between days on Today with a sideways swipe (spec F3, Q25), ported from the motion prototype: anywhere on the
/// board when the bubbles sit still, and when they scroll (five or more), only once they're at the end the swipe goes
/// that way. The board follows the finger at about a third of its speed, and only past 180 pt of finger travel does it
/// change day; past the first and last day it barely moves. Plain numbers, so a test can check every rule.
struct DayPaging {
    /// Finger travel that changes day, and how much of it the board follows (spec Q25, the prototype's numbers).
    static let distance: CGFloat = 180
    static let follow: CGFloat = 0.35
    /// Past the first or last day the board barely follows.
    static let edgeFollow: CGFloat = 0.15
    /// Before a swipe counts as changing day it must be clearly sideways and go this far, so a scroll or a hold that
    /// wanders never changes day.
    static let start: CGFloat = 22
    static let sideways: CGFloat = 1.6

    /// The day showing, 0 for today, and how many days the board has (today and the next 6).
    var day: Int
    let days: Int

    /// Whether a drag that has moved `translation` should change day rather than scroll the bubbles. With no strip
    /// (four or fewer) every sideways swipe pages; with one, only past its end in that direction.
    static func pages(_ translation: CGSize, hasStrip: Bool, atStart: Bool, atEnd: Bool) -> Bool {
        pastEnds(translation.width, hasStrip: hasStrip, atStart: atStart, atEnd: atEnd) && clearlySideways(translation)
    }

    /// The bubbles can't scroll any further the way the finger is going (or don't scroll at all).
    static func pastEnds(_ width: CGFloat, hasStrip: Bool, atStart: Bool, atEnd: Bool) -> Bool {
        !hasStrip || (width < 0 && atEnd) || (width > 0 && atStart)
    }

    /// While the bubbles scroll: pushed past the strip's end by a clearly sideways drag, the same swipe goes on to
    /// change day. A diagonal drag that reaches the end only bumps it.
    static func handsOver(_ translation: CGSize, pastStripEnd: Bool) -> Bool {
        pastStripEnd && clearlySideways(translation)
    }

    /// While changing day: the swipe (`width` since it began changing day) turned back toward bubbles that can still
    /// scroll that way, so it goes back to scrolling them first.
    static func turnsBack(_ width: CGFloat, hasStrip: Bool, atStart: Bool, atEnd: Bool) -> Bool {
        width != 0 && !pastEnds(width, hasStrip: hasStrip, atStart: atStart, atEnd: atEnd)
    }

    /// Far enough and clearly sideways to count as changing day.
    static func clearlySideways(_ translation: CGSize) -> Bool {
        abs(translation.width) > start && abs(translation.width) > abs(translation.height) * sideways
    }

    /// No day that way: today going back, the last day going forward.
    func atEdge(_ width: CGFloat) -> Bool { (width > 0 && day == 0) || (width < 0 && day == days - 1) }

    /// How far the board follows a finger that has moved `width`.
    func shift(_ width: CGFloat) -> CGFloat { width * (atEdge(width) ? Self.edgeFollow : Self.follow) }

    /// Past the line: letting go now changes day (it clicks as it crosses).
    func armed(_ width: CGFloat) -> Bool { !atEdge(width) && abs(width) >= Self.distance }

    /// The day a swipe of `width` lands on when let go: the next or the one before only past the line, so a quick
    /// flick alone never changes day.
    func landing(_ width: CGFloat) -> Int {
        guard armed(width) else { return day }
        return day + (width < 0 ? 1 : -1)
    }

    /// The day the cue at the edge names while swiping, if there is one that way.
    func cue(_ width: CGFloat) -> Int? {
        let next = day + (width < 0 ? 1 : -1)
        return width == 0 || !(0..<days).contains(next) ? nil : next
    }

    /// The line over the title on another day, "Sun, Nov 29 · Planned" (the header shows it in capitals), from its date
    /// ("2026-11-29"); the title is its short name ("Sun").
    static func dateLine(_ date: String) -> String { "\(TodayView.headerDate(date)) · Planned" }
}
