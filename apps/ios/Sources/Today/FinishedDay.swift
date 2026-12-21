import Foundation
import NudgeUI
import SwiftUI

/// What the newest day settled through the check-in did, as GET /today's `finished` says (specs/008-stars-streak,
/// "Finishing the check-in"): back after several days away, one for the newest day, with the streak's change and each
/// friend's pips summed over all of them.
struct FinishedDay: Equatable, Sendable {
    struct PipMove: Equatable, Sendable {
        let friendId: String
        let from: Int
        let to: Int
    }

    /// "2026-12-14".
    let day: String
    /// It showed up or was quiet; false is missed.
    let cleared: Bool
    let streak: (from: Int, to: Int)
    /// Friends whose pips changed, up first (the server's order).
    let pips: [PipMove]

    static func == (a: Self, b: Self) -> Bool {
        a.day == b.day && a.cleared == b.cleared && a.streak == b.streak && a.pips == b.pips
    }

    /// The flame rolls up: the streak went up (a quiet or missed day leaves it).
    var rolls: Bool { streak.to > streak.from }

    /// The dark chip's words: "Monday cleared" (it shows the streak after a line), "Monday missed · clear today to keep
    /// your streak", or just "Monday missed" with no streak (none yet, or the miss ended it).
    var chipTitle: String {
        let name = LocalDay.words(day, .dateTime.weekday(.wide))
        if cleared { return "\(name) cleared" }
        return streak.to > 0 ? "\(name) missed · clear today to keep your streak" : "\(name) missed"
    }

    /// The pip chip's rows, for friends still on the list (`who` gives the name as saved and their photo); a friend
    /// it can't find is left out.
    func pipRows(_ who: (String) -> (name: String, photo: Image?)?) -> [PipChanges.Change] {
        pips.compactMap { move in
            who(move.friendId).map {
                PipChanges.Change(id: move.friendId, name: $0.name, photo: $0.photo, from: move.from, to: move.to)
            }
        }
    }
}
