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

    /// Lines that came in. Answers whether the chat follows them to the end: always after your own message (you just
    /// sent it, so you're back at the newest), otherwise only while the pill isn't showing.
    mutating func arrived(_ lines: some Collection<ChatItem>) -> Bool {
        if lines.contains(where: \.isYourLine) {
            reset()
            return true
        }
        if shown { newCount += lines.filter(\.isNudgeLine).count }
        return !shown
    }

    /// Nudge is done: whether the chat goes to the top of its answer. Not for the app's own line ("Couldn't reach
    /// Nudge"), which comes at the end: after a Retry on a long reply, the top would leave it out of sight.
    func followsAnswer(last: ChatItem?) -> Bool { !shown && last?.isAppLine != true }

    /// Back at the newest.
    mutating func reset() {
        shown = false
        newCount = 0
    }
}

extension ChatItem {
    /// One of Nudge's lines: a message, for "2 new".
    var isNudgeLine: Bool {
        switch body {
        case .nudge, .ideas: true
        default: false
        }
    }

    /// One of the app's own lines ("Couldn't reach Nudge"), not Nudge's, or the suggestions under one.
    var isAppLine: Bool {
        switch body {
        case .nudge(_, false, _), .suggestions: true
        default: false
        }
    }

    /// A message you sent.
    var isYourLine: Bool { if case .you = body { true } else { false } }
}
