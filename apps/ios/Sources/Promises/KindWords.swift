import NudgeUI
import SwiftUI

/// What a promise's words sound like it counts as ("Give him a christmas gift" sounds like Give), for the quiet line
/// under Counts as (`specs/014-quick-promise`, point 8; Tim, 2026-12-16). A short list of words on the phone, never an
/// AI call. It guesses only when the words point to one kind, and never changes the kind by itself.
enum KindWords {
    /// The one kind the words point to; nil when they point to none, or to more than one ("Call Sam about dinner").
    static func guess(_ words: String) -> CountsAs? {
        let found = Set(
            words.lowercased().split { !$0.isLetter }.compactMap { kinds[String($0)] })
        return found.count == 1 ? found.first : nil
    }

    /// "Sounds like a gift", said before "Count it as Give".
    static func soundsLike(_ kind: CountsAs) -> String {
        switch kind {
        case .text: "Sounds like a text"
        case .call: "Sounds like a call"
        case .give: "Sounds like a gift"
        case .play: "Sounds like a game"
        case .help: "Sounds like helping out"
        case .meetUp: "Sounds like meeting up"
        case .thinkOfThem: "Sounds like thinking of them"
        }
    }

    /// Whole words that each point to one kind. Kept short and plain: a word that could mean two kinds isn't here.
    private static let kinds: [String: CountsAs] = {
        let lists: [(CountsAs, [String])] = [
            (.text, ["text", "texts", "message", "dm", "whatsapp", "imessage"]),
            (.call, ["call", "phone", "facetime"]),
            (.give, ["gift", "gifts", "present", "presents", "give", "flowers", "bouquet"]),
            (
                .play,
                [
                    "play", "game", "games", "basketball", "tennis", "golf", "soccer", "football", "pickleball",
                    "chess", "bowling", "poker",
                ]
            ),
            (.help, ["help", "babysit", "fix"]),
            (
                .meetUp,
                [
                    "coffee", "lunch", "dinner", "breakfast", "brunch", "drinks", "meet", "hang", "visit", "movie",
                    "movies",
                ]
            ),
        ]
        return Dictionary(uniqueKeysWithValues: lists.flatMap { kind, words in words.map { ($0, kind) } })
    }()
}

/// "Sounds like a gift · Count it as Give", under the card's Counts as row: one tap switches the kind.
struct SoundsLikeLine: View {
    let kind: CountsAs
    let take: () -> Void

    var body: some View {
        Button(action: take) {
            Label("\(KindWords.soundsLike(kind)) · Count it as \(kind.title)", systemImage: kind.systemImage)
                .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                // Drawn as a line of words; the tap area is the full 44.
                .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sounds-like")
        .padding(.vertical, -NudgeSpace.s)
    }
}
