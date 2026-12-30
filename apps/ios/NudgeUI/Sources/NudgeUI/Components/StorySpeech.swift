import SwiftUI

/// Nudge's own letters: how it talks until you say hi.
enum AlienWords {
    /// What VoiceOver says for them.
    static let label = "Nudge says something in its own language."
    static let letters = Array("⟟⋔⏃⌰⍜⎍⟒⌇⏁☊⍀⟊⌿")

    /// The same words always come out the same, with their spaces kept.
    static func from(_ words: String) -> String {
        String(words.enumerated().map { $1 == " " ? " " : letters[$0 * 5 % letters.count] })
    }
}

/// What Nudge says on the hello card. `name` stands on a line of its own.
public struct StorySpeech: Equatable, Sendable {
    public let name: String?
    public let words: String

    public init(name: String? = nil, _ words: String) {
        self.name = name
        self.words = words
    }

    var all: String { [name, words].compactMap(\.self).joined(separator: " ") }

    /// How long to wait after the first `said` letters, so it sounds like talking: a breath at commas, a stop between
    /// sentences, a longer one before a short last line, and stretched letters ("realllllyyy") drawn out.
    static func pause(after said: Int, of words: [Character]) -> Duration {
        let last = words[said - 1]
        let left = words.count - said
        if ".!?".contains(last) { return .milliseconds(left == 0 ? 0 : left < 18 ? 850 : 480) }
        if last == "," { return .milliseconds(220) }
        if last == " " { return .milliseconds(55) }
        let isStretched =
            said > 1 && words[said - 2] == last
            && (left > 0 && words[said] == last || said > 2 && words[said - 3] == last)
        return .milliseconds(isStretched ? 110 : 32)
    }
}

/// The white card Nudge talks on. It says its letters until there's a `speech`, which it types out; a tap finishes it.
public struct StoryCard: View {
    public enum Saying: Equatable, Sendable {
        case alien(String)
        case thinking
        case speech(StorySpeech)
    }

    let saying: Saying
    @State private var said = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artMoment) private var moment

    public init(_ saying: Saying) { self.saying = saying }

    public var body: some View {
        Group {
            switch saying {
            case .alien(let words): AlienTalk(words: words)
            case .thinking: Text("…").font(NudgeFont.pageName).accessibilityHidden(true)
            case .speech(let speech): typed(speech)
            }
        }
        .foregroundStyle(StoryColor.ink)
        .multilineTextAlignment(.center)
        .padding(.vertical, 18).padding(.horizontal, 22)
        .frame(maxWidth: .infinity, minHeight: 158)
        .background(StoryColor.card, in: .rect(cornerRadius: 26))
        .contentShape(.rect)
        .onTapGesture { said = .max }
        .task(id: saying) { await type() }
    }

    /// The unsaid part is there but clear, so the card never moves.
    private func typed(_ speech: StorySpeech) -> some View {
        let shown = reduceMotion || moment != nil ? Int.max : said
        let name = speech.name ?? ""
        let before = name.isEmpty ? 0 : name.count + 1
        return VStack(spacing: 6) {
            if !name.isEmpty { Text(Self.part(name, said: shown)).font(NudgeFont.pageName) }
            Text(Self.part(speech.words, said: shown - min(shown, before))).font(NudgeFont.bubbleTitle(19))
        }
        .accessibilityElement()
        .accessibilityLabel(speech.all)
    }

    private static func part(_ words: String, said: Int) -> AttributedString {
        var unsaid = AttributedString(words.dropFirst(said))
        unsaid.foregroundColor = .clear
        return AttributedString(words.prefix(said)) + unsaid
    }

    private func type() async {
        said = 0
        guard case .speech(let speech) = saying else { return }
        AccessibilityNotification.Announcement(speech.all).post()
        let words = Array(speech.all)
        while said < words.count {
            said += 1
            // Cancelled: something else is being said.
            guard (try? await Task.sleep(for: StorySpeech.pause(after: said, of: words))) != nil else { return }
        }
    }
}

/// Letters that come out one at a time and keep changing, with a breath every few seconds. VoiceOver reads a plain label.
private struct AlienTalk: View {
    let words: String
    @State private var letters: [Character] = []
    @State private var out = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artMoment) private var moment

    private var isStill: Bool { reduceMotion || moment != nil }

    var body: some View {
        let shown = letters.isEmpty ? Array(AlienWords.from(words)) : letters
        HStack(spacing: 0) {
            ForEach(shown.indices, id: \.self) { index in
                Text(String(shown[index])).font(NudgeFont.bubbleTitleStandard)
                    .frame(width: shown[index] == " " ? 5 : 14.4)
                    .opacity(isStill || index < out ? 1 : 0)
            }
        }
        .dynamicTypeSize(.large)
        .accessibilityElement()
        .accessibilityLabel(AlienWords.label)
        .task { if !isStill { await talk() } }
    }

    private func talk() async {
        letters = Array(AlienWords.from(words))
        let spots = letters.indices.filter { letters[$0] != " " }
        var beat = 0
        while (try? await Task.sleep(for: .milliseconds(90))) != nil {
            // "Hello?", a pause, then the rest.
            let last = min(beat < 6 ? beat : max(5, beat - 5), spots.count - 1)
            out = spots[last] + 1
            beat += 1
            guard beat % 34 < 26 else { continue }
            for _ in 0..<4 {
                letters[spots[.random(in: 0...last)]] = AlienWords.letters[.random(in: AlienWords.letters.indices)]
            }
        }
    }
}

/// A few words over Nudge's head, when you play with it.
public struct StorySaying: View {
    let words: String
    let isAlien: Bool

    public init(_ words: String, isAlien: Bool = false) {
        self.words = isAlien ? AlienWords.from(words) : words
        self.isAlien = isAlien
    }

    public var body: some View {
        Text(words).font(NudgeFont.chip).foregroundStyle(StoryColor.ink).fixedSize()
            .padding(.vertical, NudgeSpace.s).padding(.horizontal, 14)
            .background(StoryColor.card, in: .rect(cornerRadius: 18))
            .accessibilityLabel(isAlien ? AlienWords.label : words)
    }
}

/// The gallery's and the snapshot's.
struct StorySpeechStates: View {
    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            StoryCard(.alien("Hello? Is this on?"))
            StoryCard(.thinking)
            StoryCard(.speech(.init(name: "I'm Nudge.", "The owl called me an alien. I think you're the alien.")))
            StorySaying("That tickles!")
        }
        .padding(NudgeSpace.xl)
        .background(StoryColor.ink, in: .rect(cornerRadius: NudgeRadius.card))
    }
}

#Preview("Nudge talking") { StorySpeechStates().padding() }
