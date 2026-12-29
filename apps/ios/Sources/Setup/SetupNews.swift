/// What's new with the friend you picked (specs/019-first-setup, step 5).
enum SetupNews: Equatable {
    case job, moved, trip, hardWeek
    case typed(String)

    static let choices: [SetupNews] = [.job, .moved, .trip, .hardWeek]
    /// The most you can type here: a line, so it fits above the text you write to them.
    static let limit = TypedLimit(most: 80, counterFrom: 70)

    /// As you tapped or typed it, and as it's saved on their page.
    var words: String {
        switch self {
        case .job: "New job"
        case .moved: "Moved"
        case .trip: "Going on a trip"
        case .hardWeek: "Hard week"
        case .typed(let words): words
        }
    }
}
