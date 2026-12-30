import NudgeUI
import SwiftUI

/// The first talk with Nudge (specs/019-first-setup, screen 2): you pick what to say and it answers.
enum StoryChat: CaseIterable {
    case hello, owl, name, bubbles, why

    var saying: StoryCard.Saying {
        switch self {
        case .hello: .alien("Hello? Is this on?")
        case .owl:
            .speech(
                .init(
                    "Oh, English! A great owl once taught me that. He would always get realllllyyy angry when I missed a lesson. Miss that guy."
                ))
        case .name:
            .speech(
                .init(
                    name: "I'm Nudge.", "The owl called me an alien. I think you're the alien. Ooh, a bubble!"))
        case .bubbles:
            .speech(.init("I love bubbles! Where I'm from, we keep our favorite things in them."))
        case .why:
            .speech(
                .init("Oh, right! I heard you from way out there. It sounded like you were hoping for something."))
        }
    }

    /// What you can say back.
    var reply: String {
        switch self {
        case .hello: "Um, hi. Do you speak English?"
        case .owl: "What are you?"
        case .name: "You like bubbles?"
        case .bubbles: "So why are you here?"
        case .why: "Maybe I was"
        }
    }

    var move: NudgeFilm.Move? {
        switch self {
        case .hello: nil
        case .owl: .joy
        case .name, .why: .spark
        case .bubbles: .dance
        }
    }

    var next: StoryChat? {
        let all = Self.allCases
        return all.firstIndex(of: self).flatMap { all.indices.contains($0 + 1) ? all[$0 + 1] : nil }
    }
}

struct StoryHello: View {
    let play: StoryPlay
    let onEnd: () -> Void
    @State private var chat = StoryChat.hello
    @State private var isAnswered = false

    var body: some View {
        VStack(spacing: 0) {
            StoryCard(isAnswered ? .thinking : chat.saying)
            Spacer()
            StoryButton(chat.reply, isSaid: isAnswered) { answer() }.id(chat)
        }
        .task(id: isAnswered) { if isAnswered { await goOn() } }
        .task(id: chat) { await playAlong() }
    }

    private func answer() {
        play.touch()
        play.stopTalking()
        play.hasMet = true
        if chat.next == nil { onEnd() } else { isAnswered = true }
    }

    private func goOn() async {
        guard let next = chat.next, (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
        chat = next
        isAnswered = false
        if let move = next.move { play.start(move) }
    }

    /// What happens around Nudge as it says this. Your next answer stops what hasn't come yet.
    private func playAlong() async {
        do {
            switch chat {
            case .hello, .owl: break
            case .name:
                try await Task.sleep(for: .seconds(2.6))
                play.blow(.carried)
            case .bubbles:
                play.popCarried()
                for bubble in StoryBubble.drifting {
                    play.blow(bubble)
                    try await Task.sleep(for: .milliseconds(260))
                }
            case .why:
                try await Task.sleep(for: .seconds(4.5))
                if !play.hasPlayed { play.say("Psst. You can tap me.") }
            }
        } catch {}  // Only a cancelled wait.
    }
}
