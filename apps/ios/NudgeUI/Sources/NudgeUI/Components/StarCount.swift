/// The stars as short words, for a place with little room.
public enum StarCount {
    /// "45", and from 10,000 in thousands ("12.4k"), rounded down, so they never show more than you have.
    public static func shown(_ stars: Int) -> String {
        guard stars >= 10_000 else { return "\(stars)" }
        let hundreds = stars % 1000 / 100
        return hundreds == 0 ? "\(stars / 1000)k" : "\(stars / 1000).\(hundreds)k"
    }
}
