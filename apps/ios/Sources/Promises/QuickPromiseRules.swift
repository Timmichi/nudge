import Foundation
import NudgeUI

/// The Who step of a new promise (`specs/014-quick-promise`): you, or friends, never both; at most 5 friends (the
/// server's limit); typing narrows the faces; Return picks the first one shown.
struct WhoPick: Equatable {
    /// Your own face's id.
    static let me = "me"

    /// Friend ids in the order picked, or just `me`.
    private(set) var picked: [String] = []

    /// Still on the Who step: nothing has been picked yet, so the title is the name filter and Return picks. Once a
    /// face is picked the title holds What for good, even if every face comes off again.
    private(set) var choosing = true

    /// - Parameter picked: who the sheet opens with (spec 7, a friend's page): then it starts on What.
    init(picked: [String] = []) {
        self.picked = picked
        choosing = picked.isEmpty
    }

    var isMe: Bool { picked == [Self.me] }
    var friendIds: [String] { isMe ? [] : picked }

    /// A tap on a face: picks it, or takes it off when it's picked. Me can't join friends, nor a friend Me, and a sixth
    /// friend isn't added.
    mutating func tap(_ id: String) {
        choosing = false
        if let index = picked.firstIndex(of: id) {
            picked.remove(at: index)
        } else if id == Self.me {
            if picked.isEmpty { picked = [Self.me] }
        } else if !isMe, picked.count < FriendPicker.most {
            picked.append(id)
        }
    }

    /// The faces to show, in order: Me while no friend is picked, then the friends while Me isn't. While choosing,
    /// only the ones whose name has what was typed (Me answers to "me"); after that, the title's words are What and
    /// filter nothing.
    func shown(_ friends: [(id: String, name: String)], typed: String) -> [String] {
        let typed = choosing ? typed.trimmingCharacters(in: .whitespaces) : ""
        let showsMe = friendIds.isEmpty && (typed.isEmpty || "me".hasPrefix(typed.lowercased()))
        let others = isMe ? [] : friends.filter { typed.isEmpty || $0.name.localizedCaseInsensitiveContains(typed) }
        return (showsMe ? [Self.me] : []) + others.map(\.id)
    }

    /// The face Return picks: the first one shown, while choosing.
    func ringed(_ shown: [String]) -> String? { choosing ? shown.first : nil }

    /// The title's words before anything is typed.
    func prompt(names: [String]) -> String {
        if choosing { return "Who's it for?" }
        if isMe || names.isEmpty { return "What will you do?" }
        return "What will you do for \(PromiseItem.joined(names))?"
    }

    /// "New promise · Just me", "New promise · Noah & Priya".
    func eyebrow(names: [String]) -> String {
        if isMe { return "New promise · Just me" }
        return names.isEmpty ? "New promise" : "New promise · \(PromiseItem.joined(names))"
    }
}

/// A day typed on the Day step: "fri", "tom", "27".
enum DayWords {
    /// The days the picks offer: today and the next 6.
    static func week(from today: String) -> [String] { (0...6).map { LocalDay.adding($0, to: today) } }

    /// The day `typed` means, from `today` on, or nil: "today", "tom" (or "tmr"), a weekday from 2 letters ("fr",
    /// "fri", "friday"; today when it's that weekday), or a date ("27": the next 27th, today included).
    static func day(_ typed: String, today: String) -> String? {
        let words = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard !words.isEmpty else { return nil }
        if let date = Int(words) {
            guard (1...31).contains(date) else { return nil }
            return (0..<62).lazy.map { LocalDay.adding($0, to: today) }
                .first { LocalDay.words($0, .dateTime.day()) == String(date) }
        }
        guard words.count >= 2 else { return nil }
        if "today".hasPrefix(words) { return today }
        if "tomorrow".hasPrefix(words) || words == "tmr" || words == "tmrw" { return LocalDay.adding(1, to: today) }
        return week(from: today).first { LocalDay.words($0, .dateTime.weekday(.wide)).lowercased().hasPrefix(words) }
    }
}

/// A time typed on the Time step: "7", "7p", "7:30", "730pm".
enum TimeWords {
    enum Pick: Equatable {
        case noTime
        /// "19:00", as the server takes a time.
        case at(String)
    }

    /// The picks before anything is typed: no time, then times people often pick.
    static let usual: [Pick] = [.noTime, .at("09:00"), .at("12:00"), .at("18:00"), .at("19:00")]

    /// The times `typed` can mean, earliest first ("7" is 7 AM and 7 PM; "7p" is 7 PM; "12" is noon), or none. "no"
    /// is no time; nothing typed is `usual`.
    static func times(_ typed: String) -> [Pick] {
        let words = typed.lowercased().filter { !$0.isWhitespace && $0 != "." }
        guard !words.isEmpty else { return usual }
        if "notime".hasPrefix(words) { return [.noTime] }
        let number = words.prefix { $0.isNumber || $0 == ":" }
        let rest = words.dropFirst(number.count)
        guard rest.isEmpty || "am".hasPrefix(rest) || "pm".hasPrefix(rest), let (hour, minute) = Self.clock(number)
        else { return [] }
        func clock(_ hour24: Int) -> Pick { .at(String(format: "%02d:%02d", hour24, minute)) }
        let morning = clock(hour == 12 ? 0 : hour)
        let evening = clock(hour == 12 ? 12 : hour + 12)
        if rest.hasPrefix("a") { return [morning] }
        if rest.hasPrefix("p") || hour == 12 { return [evening] }
        return [morning, evening]
    }

    /// The hour (1 to 12) and minute in "7", "730", "1030" or "7:30". With a colon the minutes are what follows it,
    /// and one digit there is still being typed: "12:3" is on its way to 12:30.
    private static func clock(_ number: Substring) -> (hour: Int, minute: Int)? {
        let parts = number.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let hourDigits: Substring
        var minuteDigits: Substring
        if parts.count == 2 {
            (hourDigits, minuteDigits) = (parts[0], parts[1])
            if minuteDigits.count == 1 { minuteDigits += "0" }
        } else {
            let digits = parts.first ?? ""
            (hourDigits, minuteDigits) = digits.count <= 2 ? (digits, "") : (digits.dropLast(2), digits.suffix(2))
        }
        guard (1...2).contains(hourDigits.count), minuteDigits.count <= 2, !minuteDigits.contains(":"),
            let hour = Int(hourDigits), let minute = minuteDigits.isEmpty ? 0 : Int(minuteDigits),
            (1...12).contains(hour), (0...59).contains(minute)
        else { return nil }
        return (hour, minute)
    }

    /// Which to light: on a later day, the first; on today, the first not already past `now` ("10:30"; the current
    /// minute isn't past), or nothing when every one has passed, so Return never makes a promise for a time that's over.
    static func lit(_ picks: [Pick], day: String, today: String, now: String) -> Pick? {
        guard day == today else { return picks.first }
        return picks.first {
            if case .at(let time) = $0 { return time >= now }
            return true
        }
    }
}
