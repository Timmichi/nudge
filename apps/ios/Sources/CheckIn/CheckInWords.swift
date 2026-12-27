import Foundation

/// Letting go of a promise by calling it off on its day or later.
enum LetGoWords {
    /// "This puts out your 22-day flame, and Mom shows Drifting." `flame` is its days while it burns or is paused,
    /// else 0.
    static func cost(flame: Int, names: [String]) -> String {
        let shows = "\(CheckInWords.joined(names)) \(names.count == 1 ? "shows" : "show") Drifting"
        return flame > 0 ? "This puts out your \(flame)-day flame, and \(shows)." : "\(shows) until you catch up."
    }
}

struct CheckInWords {
    /// "Leo, Mia and Sam".
    static func joined(_ words: [String]) -> String {
        guard words.count > 1, let last = words.last else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }
}
