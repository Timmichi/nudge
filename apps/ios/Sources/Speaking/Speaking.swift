import Foundation
import NudgeUI
import Observation

/// Talking to Nudge (spec 010, "Speaking"; task I4): tap the mic to start, ✓ to finish, ✕ to throw it away, and it
/// stops by itself at 2:00, never on a pause. Apple's speech-to-text runs on the phone, so the audio never leaves it.
/// After ✓ your raw words go in the box at once, and the server's tidied words replace them a moment later. Tidying is
/// the only AI call, and only the server makes it.
@MainActor @Observable final class Speaking {
    /// Where you're talking now, if anywhere: that box shows the listening bar in its place.
    private(set) var listeningIn: Place?
    var listening: Bool { listeningIn != nil }
    /// How loud you've been lately, oldest first, for the waveform.
    private(set) var levels: [CGFloat] = []
    /// How long you've talked.
    private(set) var elapsed: Duration = .zero

    /// The boxes with a mic. One microphone serves them all, so each shows and stops only its own recording (from
    /// /code-review: the chat opening by itself showed Today's).
    enum Place: Sendable { case today, chat, notes }

    /// Where the words go and what to say when something's wrong: the chat's box, Today's docked box, or Notes'.
    struct Box {
        let get: () -> String
        let set: (String) -> Void
        let say: (String) -> Void
    }

    private let api: Client
    private let listener: any Listening
    private let clock: any Clock<Duration>
    private var box: Box?
    /// The microphone is starting (asking permission, or downloading the speech model) for this box.
    private var startingIn: Place?
    /// A call, Siri or the app leaving the screen took the microphone while it was starting (from the Claude review).
    private var interruptedWhileStarting = false
    /// Starting, finishing or cancelling: the microphone is busy, so another tap waits.
    private var turning = false
    /// Bumped whenever listening stops, so the timer of an earlier recording never finishes a later one.
    private var session = 0

    init(api: Client, listener: any Listening, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.listener = listener
        self.clock = clock
    }

    /// The mic in `place`: starts listening, with the words to go into `box` after ✓.
    func start(in place: Place, into box: Box) async {
        guard listeningIn == nil, startingIn == nil, !turning else { return }
        startingIn = place
        interruptedWhileStarting = false
        let mine = session
        turning = true
        defer { turning = false }
        do {
            try await listener.start { [weak self] level in
                self?.heard(level)
            } interrupted: { [weak self] in
                self?.interrupted()
            }
        } catch {
            if session == mine { startingIn = nil }
            box.say((error as? ListeningProblem)?.words ?? SpeakingWords.couldntListen)
            return
        }
        // The box went away while the microphone was starting: it never records with nothing on screen (from
        // /code-review).
        guard session == mine else { return await listener.cancel() }
        startingIn = nil
        // Nothing was recorded yet, so there are no words to keep: it's a start that didn't work.
        if interruptedWhileStarting {
            box.say(SpeakingWords.couldntListen)
            return await listener.cancel()
        }
        self.box = box
        levels = []
        elapsed = .zero
        listeningIn = place
        session += 1
        tick(session)
    }

    /// ✓, or 2:00: your raw words go in the box after anything already typed, then the tidied ones replace them,
    /// unless you've changed the box since.
    func finish() async {
        guard listening, let box else { return }
        stop()
        turning = true
        let heard = (await listener.finish()).trimmingCharacters(in: .whitespacesAndNewlines)
        turning = false
        guard !heard.isEmpty else { return box.say(SpeakingWords.nothingHeard) }
        let typed = box.get().trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = typed.isEmpty ? heard : typed + " " + heard
        box.set(raw)
        guard case .saved(let tidy) = await SpeakingCalls.tidy(api, heard), tidy.tidied else {
            // Before Allow nothing is tidied, and that's no news: Nudge asks for its OK when the words are sent, as
            // for typed words (spec 010, decision 8).
            if await SpeakingCalls.allowed(api) != false { box.say(SpeakingWords.notTidied) }
            return
        }
        guard box.get() == raw else { return }
        box.set(typed.isEmpty ? tidy.text : typed + " " + tidy.text)
    }

    /// ✕, or `place`'s box going away: the recording is thrown away and nothing goes in the box. A start still on its
    /// way stops too. Another box's recording is left alone.
    func cancel(in place: Place? = nil) async {
        if let startingIn, place == nil || place == startingIn {
            self.startingIn = nil
            session += 1
            return
        }
        guard let listeningIn, place == nil || place == listeningIn else { return }
        stop()
        turning = true
        await listener.cancel()
        turning = false
    }

    /// A call, Siri or the app leaving the screen: a recording finishes with the words so far, and a start still on
    /// its way is remembered for when it returns.
    private func interrupted() {
        if listening {
            Task { await finish() }
        } else if startingIn != nil {
            interruptedWhileStarting = true
        }
    }

    private func stop() {
        listeningIn = nil
        session += 1
    }

    private func heard(_ level: CGFloat) {
        guard listening else { return }
        levels = Array((levels + [level]).suffix(ListeningBar.bars))
    }

    /// The timer: a second at a time, and at 2:00 it finishes by itself.
    private func tick(_ mine: Int) {
        Task { [weak self, clock] in
            while true {
                try? await clock.sleep(for: .seconds(1))
                guard let self, self.session == mine, self.listening else { return }
                self.elapsed += .seconds(1)
                if self.elapsed >= ListeningBar.longest { return await self.finish() }
            }
        }
    }
}

/// The microphone and the speech-to-text behind it. `SpeechListener` is Apple's, on the phone; tests use a fake.
@MainActor protocol Listening: AnyObject {
    /// Starts listening; `level` gets how loud it is (0 to 1) as you talk, and `interrupted` is called if something
    /// else takes the microphone (a call, Siri, the app going to the background). Throws a `ListeningProblem` it can
    /// explain.
    func start(level: @escaping @MainActor (CGFloat) -> Void, interrupted: @escaping @MainActor () -> Void)
        async throws
    /// Stops, and answers every word heard.
    func finish() async -> String
    /// Stops and forgets what was heard.
    func cancel() async
}

/// Why listening couldn't start, in words that say what to do.
enum ListeningProblem: Error {
    case noMicrophone, language

    var words: String {
        switch self {
        case .noMicrophone: "Nudge needs the microphone to hear you. Turn it on in Settings › Nudge, or type instead."
        case .language: "Talking to Nudge doesn't work in your phone's language yet. Type it instead."
        }
    }
}

enum SpeakingWords {
    static let couldntListen = "Couldn't start listening. Try again, or type it."
    static let nothingHeard = "Nudge didn't hear any words. Tap the mic and try again."
    static let notTidied = "Not tidied: your words are as Nudge heard them."
}

/// The speaking calls (specs/010-nudge-agent, plan "Proposed routes").
enum SpeakingCalls {
    /// POST /v1/agent/tidy: your words with punctuation and without the ums. `tidied` false: your words as they were
    /// (before Allow, paused, over the limit, or Nudge can't reach its AI).
    static func tidy(_ api: Client, _ text: String) async -> Saving.Answer<(text: String, tidied: Bool)> {
        do {
            switch try await api.tidyWords(body: .json(.init(text: text))) {
            case .ok(let ok):
                let body = try ok.body.json
                return .saved((body.text, body.tidied))
            case .badRequest: return .refused("bad_request")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// GET /v1/me: whether Allow was ever tapped; nil when it couldn't be read.
    static func allowed(_ api: Client) async -> Bool? {
        guard case .ok(let ok) = try? await api.getMe(), let me = try? ok.body.json else { return nil }
        return me.agentConsent
    }
}
