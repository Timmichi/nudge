/// What's new with the friend you picked (specs/019-first-setup, step 5), and what the first bubble makes of it.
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

    /// What to ask about ("Ask about the new job"). Nil for your own words: they might not fit in a sentence.
    var topic: String? {
        switch self {
        case .job: "the new job"
        case .moved: "the new place"
        case .trip: "the trip"
        case .hardWeek: "the week"
        case .typed: nil
        }
    }
}

/// Something small to do for the friend, with a text ready to send.
struct SetupIdea: Equatable {
    let title: String
    let text: String

    /// The first one is about what's new; the others are there for Another idea.
    static func all(for news: SetupNews?, name: String) -> [SetupIdea] {
        [
            SetupIdea(title: title(for: news), text: "Hey \(name), \(opener(for: news))"),
            SetupIdea(
                title: "Ask for a show to watch", text: "Hey \(name), I need a new show. What are you watching?"),
            SetupIdea(title: "Say you miss \(name)", text: "Hey \(name), I miss you. When can we catch up?"),
        ]
    }

    private static func title(for news: SetupNews?) -> String {
        guard let news else { return "Say hi" }
        return news.topic.map { "Ask about \($0)" } ?? "Ask how it’s going"
    }

    private static func opener(for news: SetupNews?) -> String {
        switch news {
        case .job: "how’s the new job going? I want to hear about it."
        case .moved: "how’s the new place? Are you settled in yet?"
        case .trip: "when do you leave for your trip? Tell me where you’re going."
        case .hardWeek: "how are you doing this week? I’m around if you want to talk."
        case .typed, nil: "it’s been a while. How have you been?"
        }
    }
}
