/// The stars as short words, for a place with little room.
public enum StarCount {
    /// "45", "12.4k" from 10,000, or the week's stars against its limit ("770 / 800") when `week` isn't nil (main spec
    /// F7: within 100 of the limit); the screen decides when.
    public static func shown(_ stars: Int, week: (stars: Int, limit: Int)? = nil) -> String {
        week.map { "\($0.stars) / \($0.limit)" } ?? short(stars)
    }

    /// From 10,000 the stars are in thousands, rounded down ("12.4k"), so they never show more than you have.
    private static func short(_ stars: Int) -> String {
        guard stars >= 10_000 else { return "\(stars)" }
        let hundreds = stars % 1000 / 100
        return hundreds == 0 ? "\(stars / 1000)k" : "\(stars / 1000).\(hundreds)k"
    }
}
