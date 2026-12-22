/// The one tap a swipe on a tray row drops: the one iOS sends as that swipe's finger lifts. The row slides along with
/// the finger, so the lift lands on whatever is under it by then (the words, the tick box, the details mark), and that
/// tap isn't the user's. Every tap after it goes through, even straight after a swipe.
struct SwipeTaps {
    /// Counts the swipes, so a late "no tap came" for one swipe never clears the next one's.
    private(set) var swipes = 0
    /// The swipe whose lift's tap is still to come.
    private var waiting: Int?

    /// A drag on the row turned out sideways: the next tap is its lift's.
    mutating func began() {
        swipes += 1
        waiting = swipes
    }

    /// A tap came: false for the swipe's own lift, which is dropped, true for any other.
    mutating func take() -> Bool {
        guard waiting != nil else { return true }
        waiting = nil
        return false
    }

    /// That swipe's lift sent no tap (iOS cancelled the drag, or a moment passed): the next tap is a real one. Does
    /// nothing once a newer swipe has begun.
    mutating func noTap(after swipe: Int) {
        if waiting == swipe { waiting = nil }
    }
}
