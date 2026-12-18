import Foundation

/// When the chat shows "Latest ⌄" (spec 010, "Back to the newest"): scrolled up more than a screen from the bottom, it
/// shows; near the bottom it hides. "2 new ⌄" counts Nudge's lines that came while it showed.
struct LatestRule: Equatable {
    private(set) var shown = false
    private(set) var newCount = 0

    /// Near enough to the bottom to hide it.
    static let near: CGFloat = 60

    /// `fromBottom`: how far the chat is scrolled up from its end; `screen`: the chat's visible height.
    mutating func scrolled(fromBottom: CGFloat, screen: CGFloat) {
        if fromBottom > screen {
            shown = true
        } else if fromBottom < Self.near {
            reset()
        }
    }

    /// Nudge's lines that came in.
    mutating func arrived(_ count: Int) { if shown { newCount += count } }

    /// Back at the newest.
    mutating func reset() {
        shown = false
        newCount = 0
    }
}

extension ChatItem {
    /// One of Nudge's lines: a message, for "2 new".
    var isNudgeLine: Bool { if case .nudge = body { true } else { false } }
}
