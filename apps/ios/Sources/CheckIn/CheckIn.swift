import Foundation

/// The stars after an answer: all of them, and this week's.
struct StarsNow: Equatable, Sendable {
    /// An answer that paid or took back stars says so, so Today's count moves at once. Its object is a `StarsNow`.
    static let moved = Notification.Name("StarsNow.moved")

    let total: Int
    let week: Int
}
