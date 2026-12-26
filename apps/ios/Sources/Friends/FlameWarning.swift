import Foundation

/// Your flame as Today last read it, for what the Friends screens say about it (specs/008-stars-streak, "The flame").
struct FlameNow: Equatable {
    /// 0 while it's out, or before Today is read.
    var days = 0
    /// The server's today ("YYYY-MM-DD"); nil before Today is read.
    var today: String?
}

extension TodayStore {
    var flameNow: FlameNow { FlameNow(days: board?.streak ?? 0, today: board?.days.first?.date) }
}

enum FlameWarning {
    /// "Leo is late, so this puts out your 22-day flame.": what a break, no rhythm or removing them costs, said before
    /// you confirm (specs/003-friends, "It can't save the flame"). Nil when it costs nothing: they're not due or late,
    /// or there's no flame to put out.
    static func words(for friend: FriendItem, flame: FlameNow) -> String? {
        guard flame.days > 0, let standing = friend.standing else { return nil }
        let name = plainName(friend.name)
        let why: String
        if standing.daysLate > 0 {
            why = "\(name) is late"
        } else if standing.tag == .due || standing.dueOn.map({ $0 == flame.today }) == true {
            // Due today stays so when a promise you let go of has them drifting.
            why = "\(name) is due today"
        } else {
            return nil
        }
        return "\(why), so this puts out your \(flame.days)-day flame."
    }
}
