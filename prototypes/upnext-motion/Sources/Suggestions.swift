import SwiftUI

// MARK: Other things to do for a rhythm nudge (board "pick, don't roll", 2026-12-14). The list is hand-written; Nudge's
// own three (in the chat) are faked here from a canned pool, steered by vibes, kinds and a few words.

/// What a catch-up counts as. Each kind has its own section in the picker and its own star value.
enum CatchUpKind: String, CaseIterable, Identifiable {
    case text, call, meetUp, give, help, play, think

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "Text"
        case .call: "Call"
        case .meetUp: "Meet up"
        case .give: "Give"
        case .help: "Help"
        case .play: "Play"
        case .think: "Think of them"
        }
    }

    var icon: String {
        switch self {
        case .text: "message"
        case .call: "phone"
        case .meetUp: "cup.and.saucer"
        case .give: "gift"
        case .help: "hands.and.sparkles"
        case .play: "gamecontroller"
        case .think: "heart"
        }
    }

    var stars: Int {
        switch self {
        case .text, .think: 10
        case .call, .give: 20
        case .meetUp, .help, .play: 30
        }
    }

    /// Needs you there in person: hidden for a friend who lives far away.
    var inPerson: Bool { self == .meetUp || self == .help }

    /// What's left once a far-away friend's in-person kinds are hidden.
    static func shown(farAway: Bool) -> [CatchUpKind] { allCases.filter { !(farAway && $0.inPerson) } }
}

/// The vibes that steer Nudge's three.
enum Vibe { case quick, lowKey, big, outdoors, free, new }

struct Suggestion: Identifiable, Hashable {
    let text: String
    let kind: CatchUpKind
    var id: String { text }
}

enum Suggestions {
    /// The hand-written list, eight of each kind: verb first, under 40 characters, no names.
    static let list: [CatchUpKind: [String]] = [
        .text: [
            "Send him a photo from your day", "Text him a song you've had on repeat", "Ask how his week is going",
            "Send a quick thinking-of-you", "Share a memory that made you smile", "Send a meme only he'd get",
            "Ask what he's been watching lately", "Wish him a good week ahead",
        ],
        .call: [
            "Ring him on your walk home", "Call just to hear how he is", "Ask how the new job is going",
            "Call and swap this week's news", "Call him while you cook dinner", "FaceTime for ten minutes",
            "Leave him a silly voice note", "Call to plan your next hangout",
        ],
        .meetUp: [
            "Grab a coffee together", "Get lunch near his work", "Go for a walk and catch up",
            "Have him over for dinner", "Try that new place in town", "Meet for a drink after work",
            "Wander the farmers market", "Catch a movie this weekend",
        ],
        .give: [
            "Send him a book you loved", "Drop off his favorite snack", "Mail him a handwritten card",
            "Send a \"first week done\" treat", "Pick up something he'd like", "Order him dinner on a long day",
            "Make him a playlist", "Print a photo of you two",
        ],
        .help: [
            "Offer a hand with a chore", "Help him fix something at home", "Give him a ride somewhere",
            "Cook him meals for the week", "Run an errand for him", "Help him settle into his new place",
            "Proofread something for him", "Water his plants while he's away",
        ],
        .play: [
            "Shoot hoops after work", "Start an online chess game", "Host a game night",
            "Go for a run together", "Play a video game online together", "Hit the climbing gym",
            "Challenge him to a word game", "Kick a ball around the park",
        ],
        .think: [
            "Pray for his week", "Write why you're grateful for him", "Look back at old photos of you two",
            "Note something to ask him next time", "Pray for his new job", "Jot down a big day coming up",
            "Think of a way to cheer him on", "Plan your next catch-up",
        ],
    ]

    static func list(_ kind: CatchUpKind) -> [Suggestion] {
        (list[kind] ?? []).map { Suggestion(text: $0, kind: kind) }
    }

    /// One canned answer from "Nudge": what it says, its kind, the vibes it fits, and words that pull it up.
    private struct Canned {
        let text: String
        let kind: CatchUpKind
        let vibes: Set<Vibe>
        let words: [String]
    }

    /// Made as if from what you know about Noah: a new job at Figma, likes basketball, runs in the morning.
    private static let pool: [Canned] = [
        Canned(text: "Ask what his team at Figma is like", kind: .text, vibes: [.quick, .lowKey, .free], words: ["job", "work", "office"]),
        Canned(text: "Send a \"first week done\" treat", kind: .give, vibes: [.big], words: ["job", "work", "office"]),
        Canned(text: "Grab lunch near his new office", kind: .meetUp, vibes: [.lowKey], words: ["office", "work", "lunch"]),
        Canned(text: "Walk to the park by his office at lunch", kind: .meetUp, vibes: [.outdoors, .lowKey, .free], words: ["office", "work", "lunch"]),
        Canned(text: "Send him a photo from your morning run", kind: .text, vibes: [.quick, .outdoors, .free], words: ["run", "morning"]),
        Canned(text: "Shoot hoops near Figma on Friday", kind: .play, vibes: [.outdoors, .free], words: ["office", "work", "friday", "weekend"]),
        Canned(text: "Call him on his commute home", kind: .call, vibes: [.quick, .lowKey, .free], words: ["work", "commute"]),
        Canned(text: "Ask how the first week at Figma went", kind: .call, vibes: [.lowKey, .free], words: ["job", "work", "office"]),
        Canned(text: "Plan a Saturday hike together", kind: .meetUp, vibes: [.outdoors, .free, .new], words: ["weekend", "saturday"]),
        Canned(text: "Get brunch this weekend", kind: .meetUp, vibes: [.lowKey], words: ["weekend", "sunday", "saturday"]),
        Canned(text: "Watch the game together Sunday", kind: .play, vibes: [.lowKey], words: ["weekend", "sunday", "game"]),
        Canned(text: "Try a climbing class together", kind: .play, vibes: [.new, .big], words: ["weekend"]),
        Canned(text: "Help him set up his new desk", kind: .help, vibes: [.lowKey, .free], words: ["office", "job", "weekend"]),
        Canned(text: "Bring him coffee on a busy morning", kind: .help, vibes: [.quick, .big], words: ["office", "work", "morning"]),
        Canned(text: "Mail him a card for the new job", kind: .give, vibes: [.lowKey], words: ["job", "cheap"]),
        Canned(text: "Send him a playlist for the commute", kind: .give, vibes: [.quick, .free, .lowKey], words: ["cheap", "free", "commute"]),
        Canned(text: "Order his favorite takeout to his door", kind: .give, vibes: [.big], words: ["far"]),
        Canned(text: "Start a run-streak challenge together", kind: .play, vibes: [.outdoors, .new, .free], words: ["run", "cheap", "morning"]),
        Canned(text: "Play online chess on your lunch breaks", kind: .play, vibes: [.quick, .free, .new], words: ["cheap", "free", "office", "lunch"]),
        Canned(text: "Pray for his first months at Figma", kind: .think, vibes: [.quick, .lowKey, .free], words: ["job", "cheap", "free"]),
        Canned(text: "Write down three things he's great at", kind: .think, vibes: [.lowKey, .free, .new], words: ["cheap", "free"]),
        Canned(text: "Voice-note him a pep talk for Monday", kind: .text, vibes: [.quick, .free], words: ["job", "monday", "cheap"]),
        Canned(text: "Plan a picnic in the park this weekend", kind: .meetUp, vibes: [.outdoors, .big, .new], words: ["weekend", "cheap"]),
        Canned(text: "FaceTime a Sunday catch-up", kind: .call, vibes: [.lowKey, .free], words: ["weekend", "sunday", "far", "cheap"]),
    ]

    /// The vibes a canned answer fits ("More like the first" asks for the same again).
    static func vibes(of s: Suggestion) -> Set<Vibe> { pool.first { $0.text == s.text }?.vibes ?? [] }

    /// Nudge's three: what fits the chosen kinds (any if none) and never what a far-away friend can't do; then the best
    /// match for the vibes and the typed words, skipping what's already been shown while there's anything new left.
    static func ask(kinds: Set<CatchUpKind>, vibes: Set<Vibe>, words: String, farAway: Bool,
                    seen: Set<String>, round: Int) -> [Suggestion] {
        let typed = words.lowercased()
        let allowed = pool.filter { c in (kinds.isEmpty || kinds.contains(c.kind)) && !(farAway && c.kind.inPerson) }
        func score(_ c: Canned) -> Int {
            c.vibes.intersection(vibes).count * 2 + c.words.filter { typed.contains($0) }.count * 3
        }
        let fresh = allowed.filter { !seen.contains($0.text) }
        let source = fresh.count >= 3 ? fresh : allowed
        // A steady shuffle per round, so asking again with the same steer still brings different ties to the top.
        let ranked = source.enumerated().sorted { a, b in
            let (sa, sb) = (score(a.element), score(b.element))
            if sa != sb { return sa > sb }
            return (a.offset * 7 + round * 5) % source.count < (b.offset * 7 + round * 5) % source.count
        }
        // Mix the kinds unless one kind was asked for: the best of each kind first, then the next best.
        var picked: [Canned] = []
        for (_, c) in ranked where picked.count < 3 && (kinds.count == 1 || !picked.contains { $0.kind == c.kind }) {
            picked.append(c)
        }
        for (_, c) in ranked where picked.count < 3 && !picked.contains(where: { $0.text == c.text }) { picked.append(c) }
        return picked.map { Suggestion(text: $0.text, kind: $0.kind) }
    }
}

/// One line in the chat with Nudge: Nudge's words and three cards, or what you said.
struct ChatLine: Identifiable {
    let id = UUID()
    let fromNudge: Bool
    let text: String
    var cards: [Suggestion] = []
}

/// Nudge's chat about one friend today: three asks a day after its opening three, and what it has shown so far.
struct NudgeAsks {
    var left = 3
    var lines: [ChatLine] = []
    var seen: Set<String> = []
}

// MARK: Chips: the app's glassy chip (the input's Promise and Reminder chips), dark when on

struct GlassChip: View {
    let title: String
    var icon: String? = nil
    var iconColor: Color? = nil
    let on: Bool
    /// The sliding dark pill, shared by a row of single-choice chips (like the tab capsule's pill).
    var pill: Namespace.ID? = nil
    var height: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon).font(.system(size: height < 36 ? 11.5 : 13, weight: .semibold))
                        .foregroundStyle(on ? .white : (iconColor ?? Palette.ink))
                }
                Text(title).font(.system(size: height < 36 ? 14 : 15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(on ? .white : Palette.ink)
            .padding(.horizontal, height < 36 ? 12 : 14)
            .frame(height: height)
            .background {
                if on {
                    if let pill {
                        Capsule().fill(Palette.ink).matchedGeometryEffect(id: "pill", in: pill)
                    } else {
                        Capsule().fill(Palette.ink).transition(.opacity)
                    }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .chromeGlass(Capsule(), onWhite: true)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
